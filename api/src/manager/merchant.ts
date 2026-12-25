import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import type { Db } from '../db/client'
import { asManager } from './lock'

export function renameMerchant(db: Db, staff: Staff, name: string) {
  return asManager(db, staff, async (tx) => {
    await tx.execute(sql`
      update orders.merchants set name = ${name} where id = ${staff.merchantId}`)
    return { id: staff.merchantId, name }
  })
}
