import { sql } from 'drizzle-orm'
import type { Staff, StaffRef } from '../auth/access'
import { inTransaction, queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'

/*
 * Every change made from the panel locks the merchant first, except selling out. That single rule
 * makes limits, positions, the last manager and simultaneous changes safe. Customers and
 * service actions never lock it, so they do not wait. The order is in staff/locks.ts.
 */

/** Runs `work` in a transaction that has the merchant locked, only for a manager. */
export function asManager<T>(db: Db, staff: Staff, work: (tx: Db) => Promise<T>): Promise<T> {
  return inTransaction(db, async (tx) => {
    await lockMerchant(tx, staff.merchantId)
    // Checked again after the lock: they may have just been demoted.
    const manager = await queryRows(
      tx,
      sql`
        select id from orders.staff_members
        where id = ${staff.id} and merchant_id = ${staff.merchantId}
          and is_active and role = 'manager'`,
    )
    if (manager.length === 0) throw new ApiError(403, 'forbidden')
    return work(tx)
  })
}

export async function lockMerchant(tx: Db, merchantId: StaffRef['merchantId']): Promise<void> {
  await tx.execute(sql`
    select id from orders.merchants where id = ${merchantId} for no key update`)
}
