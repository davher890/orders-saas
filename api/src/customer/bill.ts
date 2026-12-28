import { sql } from 'drizzle-orm'
import { inTransaction, queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'

export type PaymentMethod = 'card' | 'cash'

/**
 * Asks staff for the bill. Any phone of the table can do it, and asking again only changes how
 * they want to pay: there is a single alert, with the time of the first request. Returns the
 * merchant whose staff must be alerted, if it is the first time.
 */
export function requestBill(db: Db, tokenHash: string, method: PaymentMethod) {
  return inTransaction(db, async (tx): Promise<string | undefined> => {
    const [session] = await queryRows<{ id: string; merchant_id: string; status: string }>(
      tx,
      sql`
        select s.id, s.merchant_id, s.status from orders.session_guests g
        join orders.table_sessions s
          on s.id = g.table_session_id and s.merchant_id = g.merchant_id
        where g.token_hash = ${tokenHash} for no key update of s`,
    )
    if (!session) throw new ApiError(404, 'session_not_found')
    if (session.status === 'closed') throw new ApiError(410, 'session_closed')
    if (session.status === 'pending') throw new ApiError(409, 'not_confirmed')

    await tx.execute(sql`
      update orders.table_sessions set status = 'bill_requested', payment_method = ${method}
      where id = ${session.id} and merchant_id = ${session.merchant_id}`)
    if (session.status !== 'open') return undefined
    await tx.execute(sql`
      insert into orders.service_tasks (merchant_id, table_session_id, kind)
      values (${session.merchant_id}, ${session.id}, 'bill')`)
    return session.merchant_id
  })
}

/** Something else has been ordered, so the bill is not the last one. The session is locked. */
export async function withdrawBill(tx: Db, merchantId: string, sessionId: string): Promise<void> {
  const reopened = await queryRows(
    tx,
    sql`
      update orders.table_sessions set status = 'open', payment_method = null
      where id = ${sessionId} and merchant_id = ${merchantId} and status = 'bill_requested'
      returning id`,
  )
  if (reopened.length === 0) return
  await tx.execute(sql`
    update orders.service_tasks set status = 'cancelled', finished_at = now()
    where table_session_id = ${sessionId} and merchant_id = ${merchantId}
      and kind = 'bill' and status in ('open', 'claimed')`)
}
