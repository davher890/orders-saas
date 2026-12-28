import { sql } from 'drizzle-orm'
import type { Staff, StaffRef } from '../auth/access'
import type { Currency } from '../currency'
import { inTransaction, queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'

/*
 * Every change made from the panel locks the merchant first, except selling out. That single rule
 * makes limits, positions, the last manager and simultaneous changes safe. Service actions never
 * lock it, and a customer's order only takes FOR KEY SHARE, which is compatible with this lock, so
 * they do not wait. The exception is changing the currency, which takes FOR UPDATE too: it waits
 * for the orders being saved, and new ones wait for it. The order is in staff/locks.ts.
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

/**
 * For a merchant already locked by `asManager`: no order can be saved until the end either.
 * Raising the lock cannot deadlock, because an order never asks for more than FOR KEY SHARE, and
 * this transaction must not lock any table or session.
 */
export async function lockMerchantAgainstOrders(tx: Db, merchantId: string): Promise<void> {
  await tx.execute(sql`select id from orders.merchants where id = ${merchantId} for update`)
}

/** The current one, which cannot change until the end if the merchant is locked. */
export async function readCurrency(tx: Db, staff: StaffRef): Promise<Currency> {
  const [merchant] = await queryRows<{ currency: Currency }>(
    tx,
    sql`select currency from orders.merchants where id = ${staff.merchantId}`,
  )
  return merchant!.currency
}
