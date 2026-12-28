import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import type { Currency } from '../currency'
import { queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { asManager, lockMerchantAgainstOrders, readCurrency } from './lock'

export function renameMerchant(db: Db, staff: Staff, name: string) {
  return asManager(db, staff, async (tx) => {
    await tx.execute(sql`
      update orders.merchants set name = ${name} where id = ${staff.merchantId}`)
    return { id: staff.merchantId, name }
  })
}

export async function readMerchant(db: Db, staff: Staff) {
  const [merchant] = await queryRows<{
    name: string
    google_review_url: string | null
    currency: Currency
  }>(
    db,
    sql`
      select name, google_review_url, currency from orders.merchants
      where id = ${staff.merchantId}`,
  )
  return merchant
}

export function saveReviewUrl(db: Db, staff: Staff, url: string | null) {
  return asManager(db, staff, async (tx) => {
    await tx.execute(sql`
      update orders.merchants set google_review_url = ${url} where id = ${staff.merchantId}`)
    return { google_review_url: url }
  })
}

/**
 * Converts nothing: the same numbers are then in the new currency. That is why it cannot be done
 * while somebody has a bill to pay. Setting the one it already has always works, for retries.
 */
export function changeCurrency(db: Db, staff: Staff, currency: Currency) {
  return asManager(db, staff, async (tx) => {
    if ((await readCurrency(tx, staff)) === currency) return { currency }

    await lockMerchantAgainstOrders(tx, staff.merchantId)
    // After the lock and in its own statement, to see a table that has just been opened.
    const sessions = await queryRows(
      tx,
      sql`
        select 1 from orders.table_sessions
        where merchant_id = ${staff.merchantId} and status <> 'closed' limit 1`,
    )
    if (sessions.length > 0) throw new ApiError(409, 'tables_open')
    await tx.execute(sql`
      update orders.merchants set currency = ${currency} where id = ${staff.merchantId}`)
    return { currency }
  })
}
