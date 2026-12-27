import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { queryRows, type Db } from '../db/client'
import { asManager } from './lock'

export function renameMerchant(db: Db, staff: Staff, name: string) {
  return asManager(db, staff, async (tx) => {
    await tx.execute(sql`
      update orders.merchants set name = ${name} where id = ${staff.merchantId}`)
    return { id: staff.merchantId, name }
  })
}

export async function readMerchant(db: Db, staff: Staff) {
  const [merchant] = await queryRows<{ name: string; google_review_url: string | null }>(
    db,
    sql`select name, google_review_url from orders.merchants where id = ${staff.merchantId}`,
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
