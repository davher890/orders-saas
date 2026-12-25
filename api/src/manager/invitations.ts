import { sql } from 'drizzle-orm'
import type { Role, Staff } from '../auth/access'
import { inTransaction, isoDate, queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { sha256 } from '../hash'
import { asManager, lockMerchant } from './lock'

const MAX_PENDING_INVITATIONS = 50

/**
 * SQL condition: the invitation still works. It needs a query with these aliases: `i`
 * staff_invitations, and `c` staff_members, whoever created it.
 */
const isValid = sql`(
  i.accepted_at is null and i.revoked_at is null and i.expires_at > now()
  and c.is_active and c.role = 'manager'
)`

export async function readInvitations(db: Db, staff: Staff) {
  const rows = await queryRows<{
    id: string
    role: Role
    created_at: string
    expires_at: string
    created_by_name: string
  }>(
    db,
    sql`
      select i.id, i.role, i.created_at, i.expires_at, c.display_name as created_by_name
      from orders.staff_invitations i
      join orders.staff_members c on c.id = i.created_by and c.merchant_id = i.merchant_id
      where i.merchant_id = ${staff.merchantId} and ${isValid}
      order by i.created_at desc, i.id`,
  )
  return {
    invitations: rows.map((invitation) => ({
      ...invitation,
      created_at: isoDate(invitation.created_at),
      expires_at: isoDate(invitation.expires_at),
    })),
  }
}

/** The only time the token is seen: the database keeps its hash. */
export async function createInvitation(db: Db, staff: Staff, role: Role) {
  const token = Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString('base64url')
  const tokenHash = await sha256(token)
  return asManager(db, staff, async (tx) => {
    // The same ones as in the list, so that whoever reaches the limit can revoke some.
    const [pending] = await queryRows<{ n: number }>(
      tx,
      sql`
        select count(*)::int as n from orders.staff_invitations i
        join orders.staff_members c on c.id = i.created_by and c.merchant_id = i.merchant_id
        where i.merchant_id = ${staff.merchantId} and ${isValid}`,
    )
    if (pending!.n >= MAX_PENDING_INVITATIONS) throw new ApiError(409, 'too_many_invitations')
    const [created] = await queryRows<{ id: string; expires_at: string }>(
      tx,
      sql`
        insert into orders.staff_invitations (merchant_id, role, token_hash, created_by, expires_at)
        values (${staff.merchantId}, ${role}, ${tokenHash}, ${staff.id}, now() + interval '7 days')
        returning id, expires_at`,
    )
    return { id: created!.id, role, token, expires_at: isoDate(created!.expires_at) }
  })
}

export function revokeInvitation(db: Db, staff: Staff, id: string): Promise<void> {
  return asManager(db, staff, async (tx) => {
    const revoked = await queryRows(
      tx,
      sql`
        update orders.staff_invitations set revoked_at = coalesce(revoked_at, now())
        where id = ${id} and merchant_id = ${staff.merchantId} and accepted_at is null
        returning id`,
    )
    if (revoked.length > 0) return
    const used = await queryRows(
      tx,
      sql`
        select id from orders.staff_invitations
        where id = ${id} and merchant_id = ${staff.merchantId}`,
    )
    if (used.length > 0) throw new ApiError(409, 'invitation_used')
    throw new ApiError(404, 'invitation_not_found')
  })
}

/** For somebody who is not signed in: no names of people, nor why a link does not work. */
export async function lookUpInvitation(db: Db, tokenHash: string) {
  const [invitation] = await queryRows<{ merchant_name: string; role: Role; expires_at: string }>(
    db,
    sql`
      select m.name as merchant_name, i.role, i.expires_at
      from orders.staff_invitations i
      join orders.merchants m on m.id = i.merchant_id
      join orders.staff_members c on c.id = i.created_by and c.merchant_id = i.merchant_id
      where i.token_hash = ${tokenHash} and ${isValid}`,
  )
  if (!invitation) throw new ApiError(404, 'invitation_not_found')
  return { ...invitation, expires_at: isoDate(invitation.expires_at) }
}

/** Joins the staff. The merchant comes from the invitation, and its token is the permission. */
export function acceptInvitation(db: Db, userId: string, tokenHash: string) {
  return inTransaction(db, async (tx) => {
    const [found] = await queryRows<{ id: string; merchant_id: string }>(
      tx,
      sql`select id, merchant_id from orders.staff_invitations where token_hash = ${tokenHash}`,
    )
    if (!found) throw new ApiError(404, 'invitation_not_found')
    // Before the merchant, so that a change of name cannot slip in.
    const [account] = await queryRows<{ display_name: string }>(
      tx,
      sql`select display_name from orders.accounts where user_id = ${userId} for key share`,
    )
    if (!account) throw new ApiError(409, 'name_required')
    await lockMerchant(tx, found.merchant_id)

    const [invitation] = await queryRows<{
      role: Role
      accepted_by_user: string | null
      is_valid: boolean
    }>(
      tx,
      sql`
        select i.role, u.user_id as accepted_by_user, ${isValid} as is_valid
        from orders.staff_invitations i
        join orders.staff_members c on c.id = i.created_by and c.merchant_id = i.merchant_id
        left join orders.staff_members u
          on u.id = i.accepted_by and u.merchant_id = i.merchant_id and u.is_active
        where i.id = ${found.id}`,
    )
    // Otherwise it is a retry.
    if (invitation!.accepted_by_user !== userId) {
      if (!invitation!.is_valid) throw new ApiError(410, 'invitation_invalid')
      const [member] = await queryRows<{ is_active: boolean }>(
        tx,
        sql`
          select is_active from orders.staff_members
          where merchant_id = ${found.merchant_id} and user_id = ${userId} for no key update`,
      )
      if (member?.is_active) throw new ApiError(409, 'already_member')
      // Somebody who had been deactivated gets the same row back, with the role of the link.
      const [joined] = await queryRows<{ id: string }>(
        tx,
        sql`
          insert into orders.staff_members (merchant_id, user_id, display_name, role)
          values (${found.merchant_id}, ${userId}, ${account.display_name}, ${invitation!.role})
          on conflict (merchant_id, user_id) do update set is_active = true, role = excluded.role
          returning id`,
      )
      await tx.execute(sql`
        update orders.staff_invitations set accepted_by = ${joined!.id}, accepted_at = now()
        where id = ${found.id}`)
    }
    const [membership] = await queryRows<{ id: string; name: string; role: Role }>(
      tx,
      sql`
        select m.id, m.name, sm.role
        from orders.staff_members sm join orders.merchants m on m.id = sm.merchant_id
        where sm.merchant_id = ${found.merchant_id} and sm.user_id = ${userId}`,
    )
    return membership!
  })
}
