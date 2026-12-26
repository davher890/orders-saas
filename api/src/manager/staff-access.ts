import { sql } from 'drizzle-orm'
import type { Role, Staff } from '../auth/access'
import type { Account } from '../account/account'
import { inTransaction, isoDate, queryRows, violates, type Db } from '../db/client'
import { ApiError } from '../errors'
import { sha256 } from '../hash'
import { asManager, lockMerchant } from './lock'
import { lockMember } from './staff'

/*
 * How somebody without an account gets in: a manager shows a code, which works once, and the
 * phone that uses it keeps a key of its own. A new code leaves the previous phone out.
 */

/** The only time the code is seen: the database keeps its hash. */
export async function createAccess(db: Db, staff: Staff, id: string) {
  const code = Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString('base64url')
  const codeHash = await sha256(code)
  return asManager(db, staff, async (tx) => {
    const member = await lockMember(tx, { id, merchantId: staff.merchantId })
    if (member.hasAccount) throw new ApiError(409, 'has_account')
    if (!member.isActive) throw new ApiError(409, 'staff_inactive')
    await tx.execute(sql`
      update orders.staff_access set revoked_at = now()
      where staff_member_id = ${id} and merchant_id = ${staff.merchantId} and revoked_at is null`)
    const [created] = await queryRows<{ expires_at: string }>(
      tx,
      sql`
        insert into orders.staff_access
          (merchant_id, staff_member_id, code_hash, created_by, expires_at)
        values (${staff.merchantId}, ${id}, ${codeHash}, ${staff.id}, now() + interval '24 hours')
        returning expires_at`,
    )
    return { code, expires_at: isoDate(created!.expires_at) }
  })
}

type Found = {
  id: string
  merchant_id: string
  merchant_name: string
  name: string
  role: Role
  key_hash: string | null
  is_usable: boolean
}

/** The live access of a code. As with invitations, whoever created it must still be a manager. */
async function findAccess(db: Db, codeHash: string): Promise<Found | undefined> {
  const [found] = await queryRows<Found>(
    db,
    sql`
      select a.id, a.merchant_id, m.name as merchant_name, sm.display_name as name, sm.role,
        a.key_hash,
        a.used_at is null and a.expires_at > now() and c.is_active and c.role = 'manager'
          as is_usable
      from orders.staff_access a
      join orders.merchants m on m.id = a.merchant_id
      join orders.staff_members sm on sm.id = a.staff_member_id and sm.merchant_id = a.merchant_id
      join orders.staff_members c on c.id = a.created_by and c.merchant_id = a.merchant_id
      where a.code_hash = ${codeHash} and a.revoked_at is null and sm.is_active`,
  )
  return found
}

/** For whoever has the code. It does not say why one does not work. */
export async function lookUpAccess(db: Db, codeHash: string) {
  const found = await findAccess(db, codeHash)
  if (!found?.is_usable) throw new ApiError(404, 'access_not_found')
  return { merchant_name: found.merchant_name, name: found.name, role: found.role }
}

/** Ties the code to the phone. Repeating it with the same key is a retry. */
export function redeemAccess(
  db: Db,
  { codeHash, keyHash }: { codeHash: string; keyHash: string },
): Promise<Account> {
  return inTransaction(db, async (tx) => {
    const known = await findAccess(tx, codeHash)
    if (!known) throw new ApiError(404, 'access_not_found')
    await lockMerchant(tx, known.merchant_id)
    // Read again after the lock: it may have just been used or revoked.
    const found = await findAccess(tx, codeHash)
    if (!found || (found.key_hash !== keyHash && !found.is_usable)) {
      throw new ApiError(404, 'access_not_found')
    }
    if (found.key_hash !== keyHash) {
      try {
        await tx.execute(sql`
          update orders.staff_access set key_hash = ${keyHash}, used_at = now()
          where id = ${found.id}`)
      } catch (err) {
        // The phone makes a new key for each code.
        if (violates(err, 'staff_access_key_hash_key')) throw new ApiError(409, 'request_conflict')
        throw err
      }
    }
    return toAccount(found)
  })
}

const toAccount = (found: {
  name: string
  merchant_id: string
  merchant_name: string
  role: Role
}): Account => ({
  name: found.name,
  merchants: [{ id: found.merchant_id, name: found.merchant_name, role: found.role }],
})

/** The same as `readAccount`, for the phone of somebody without an account. */
export async function readAccountOfKey(db: Db, keyHash: string): Promise<Account> {
  const [found] = await queryRows<Parameters<typeof toAccount>[0]>(
    db,
    sql`
      select sm.display_name as name, m.id as merchant_id, m.name as merchant_name, sm.role
      from orders.staff_access a
      join orders.staff_members sm on sm.id = a.staff_member_id and sm.merchant_id = a.merchant_id
      join orders.merchants m on m.id = a.merchant_id
      where a.key_hash = ${keyHash} and a.revoked_at is null and sm.is_active`,
  )
  if (!found) throw new ApiError(401, 'session_expired')
  return toAccount(found)
}

/** Signing out. Coming back needs another code. */
export async function endAccess(db: Db, keyHash: string): Promise<void> {
  await db.execute(sql`
    update orders.staff_access set revoked_at = now()
    where key_hash = ${keyHash} and revoked_at is null`)
}
