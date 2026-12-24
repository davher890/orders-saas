import { sql } from 'drizzle-orm'
import { queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import type { Staff } from './access'

/*
 * Lock order: staff member, table, session(s) by id, tasks, items. Every staff action except
 * claiming locks the session before its tasks and items. Without that, closing a table while
 * the kitchen marks something as ready leaves deliveries of a closed session, or deadlocks.
 *
 * Each lock must be its own statement: the next one then sees what the last holder committed.
 */

export type LockedSession = {
  id: string
  status: 'pending' | 'open' | 'bill_requested' | 'closed'
  /** Null if the table was never confirmed. */
  opened_at: string | null
}

export async function lockSession(
  tx: Db,
  staff: Staff,
  sessionId: string,
): Promise<LockedSession> {
  const [session] = await queryRows<LockedSession>(
    tx,
    sql`
      select id, status, opened_at from orders.table_sessions
      where id = ${sessionId} and merchant_id = ${staff.merchantId} for no key update`,
  )
  if (!session) throw new ApiError(404, 'session_not_found')
  return session
}

/** Always sorted by id, so that two actions on several sessions cannot deadlock. */
export async function lockSessions(tx: Db, staff: Staff, sessionIds: string[]): Promise<void> {
  await tx.execute(sql`
    select id from orders.table_sessions
    where id = any(${sql.param(sessionIds)}::uuid[]) and merchant_id = ${staff.merchantId}
    order by id for no key update`)
}
