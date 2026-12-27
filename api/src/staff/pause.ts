import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { isoDate, queryRows, type Db } from '../db/client'

/**
 * Stops the orders from the customers' phones for some minutes from now, or starts them again
 * with zero. What has already been ordered goes on as usual.
 */
export async function pauseOrders(db: Db, staff: Staff, minutes: number) {
  const [updated] = await queryRows<{ orders_paused_until: string | null }>(
    db,
    sql`
      update orders.merchants
      set orders_paused_until =
        case when ${minutes}::int > 0 then now() + ${minutes}::int * interval '1 minute' end
      where id = ${staff.merchantId}
      returning orders_paused_until`,
  )
  return { orders_paused_until: isoDate(updated!.orders_paused_until) }
}
