import { sql } from 'drizzle-orm'
import type { Role } from '../auth/access'
import { inTransaction, queryRows, violates, type Db } from '../db/client'
import { ApiError } from '../errors'

export type Account = {
  /** Null for a Supabase user who has not given us a name yet. */
  name: string | null
  merchants: { id: string; name: string; role: Role }[]
}

export async function readAccount(db: Db, userId: string): Promise<Account> {
  const [account] = await queryRows<{ display_name: string; merchants: Account['merchants'] }>(
    db,
    sql`
      select a.display_name,
        (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'role', sm.role)
           order by m.name, m.id), '[]')
         from orders.staff_members sm join orders.merchants m on m.id = sm.merchant_id
         where sm.user_id = a.user_id and sm.is_active) as merchants
      from orders.accounts a where a.user_id = ${userId}`,
  )
  // Nobody belongs to a merchant without a name.
  return account ? { name: account.display_name, merchants: account.merchants } : NO_NAME
}

export const NO_NAME: Account = { name: null, merchants: [] }

/** Creates the account or renames it. Its foreign key renames the person at every merchant. */
export async function saveName(db: Db, userId: string, name: string): Promise<Account> {
  try {
    await db.execute(sql`
      insert into orders.accounts (user_id, display_name) values (${userId}, ${name})
      on conflict (user_id) do update set display_name = excluded.display_name
      where accounts.display_name <> excluded.display_name`)
  } catch (err) {
    // The user has been deleted from Supabase, and the token was still in the cache.
    if (violates(err, 'accounts_user_id_fkey')) throw new ApiError(401, 'session_expired')
    throw err
  }
  return readAccount(db, userId)
}

/** The app generates the id, so that a retry returns the merchant already created. */
export function createMerchant(db: Db, userId: string, { id, name }: { id: string; name: string }) {
  return inTransaction(db, async (tx) => {
    // The lock makes repeated requests of one person run one at a time.
    const [account] = await queryRows<{ display_name: string }>(
      tx,
      sql`
        select display_name from orders.accounts where user_id = ${userId} for no key update`,
    )
    if (!account) throw new ApiError(409, 'name_required')

    const [known] = await queryRows<{ created_by: string | null; name: string }>(
      tx,
      sql`select created_by, name from orders.merchants where id = ${id}`,
    )
    if (known) {
      if (known.created_by !== userId) throw new ApiError(409, 'request_conflict')
      return { id, name: known.name, role: 'manager' }
    }
    const created = await queryRows(
      tx,
      sql`
        insert into orders.merchants (id, name, created_by) values (${id}, ${name}, ${userId})
        on conflict (id) do nothing returning id`,
    )
    // Somebody else used the same id at this very moment.
    if (created.length === 0) throw new ApiError(409, 'request_conflict')
    await tx.execute(sql`
      insert into orders.staff_members (merchant_id, user_id, display_name, role)
      values (${id}, ${userId}, ${account.display_name}, 'manager')`)
    return { id, name, role: 'manager' }
  })
}
