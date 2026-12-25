import { sql } from 'drizzle-orm'
import type { Staff, StaffRef } from '../auth/access'
import { inTransaction, isoDate, queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { lockSessions } from './locks'
import { releaseIfMine } from './tasks'

/** Starting twice keeps the first time. */
export async function startShift(db: Db, staff: Staff) {
  const [updated] = await queryRows<{ on_shift_since: string }>(
    db,
    sql`
      update orders.staff_members set on_shift_since = coalesce(on_shift_since, now())
      where id = ${staff.id} and merchant_id = ${staff.merchantId}
        and is_active and role in ('waiter', 'manager')
      returning on_shift_since`,
  )
  // Deactivated, or given another role, since the request started.
  if (!updated) throw new ApiError(403, 'forbidden')
  return { on_shift_since: isoDate(updated.on_shift_since), released_tasks: 0 }
}

/** Also frees the tasks this person had claimed, so that no table waits for someone who left. */
export function endShift(db: Db, staff: Staff) {
  return inTransaction(db, async (tx) => {
    // First, because it makes this person's claims in progress finish, and stops new ones.
    await tx.execute(sql`
      update orders.staff_members set on_shift_since = null
      where id = ${staff.id} and merchant_id = ${staff.merchantId}`)
    return { on_shift_since: null, released_tasks: await releaseClaimedTasks(tx, staff) }
  })
}

/** For somebody whose row in staff_members this transaction has just changed. */
export async function releaseClaimedTasks(tx: Db, staff: StaffRef): Promise<number> {
  const claimed = await queryRows<{ id: string; table_session_id: string }>(
    tx,
    sql`
      select id, table_session_id from orders.service_tasks
      where merchant_id = ${staff.merchantId} and status in ('open', 'claimed')
        and claimed_by = ${staff.id}
      order by created_at, id`,
  )
  let released = 0
  if (claimed.length > 0) {
    await lockSessions(tx, staff, claimed.map((task) => task.table_session_id))
    // One at a time: two deliveries of the same table and station must merge.
    for (const task of claimed) {
      if (await releaseIfMine(tx, staff, task.id)) released++
    }
  }
  return released
}
