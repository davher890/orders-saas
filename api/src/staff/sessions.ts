import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { inTransaction, isoDate, queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { naturalOrder } from '../natural-order'
import type { ItemStatus, Station } from './items'
import { lockSession, type LockedSession } from './locks'
import { isFirstOrderOfNewPhone } from './new-phone'

/** Every table in use, and the free ones that are active. */
export async function readTables(db: Db, staff: Staff) {
  const rows = await queryRows<{
    id: string
    label: string
    session_id: string | null
    status: LockedSession['status']
    payment_method: 'card' | 'cash' | null
    created_at: string
    opened_at: string | null
    last_order_at: string | null
    server_time: string
    pending: number
    preparing: number
    ready: number
    served: number
    total_cents: string
    waiting_tasks: number
    has_new_phone_order: boolean
  }>(
    db,
    sql`
      select d.id, d.label, s.id as session_id, s.status, s.payment_method, s.created_at, s.opened_at,
        now() as server_time, i.last_order_at,
        coalesce(i.pending, 0) as pending, coalesce(i.preparing, 0) as preparing,
        coalesce(i.ready, 0) as ready, coalesce(i.served, 0) as served,
        coalesce(i.total_cents, 0) as total_cents, coalesce(t.waiting, 0) as waiting_tasks,
        exists (
          select 1 from orders.session_guests g
          join orders.orders o
            on o.session_guest_id = g.id and o.table_session_id = g.table_session_id
              and o.merchant_id = g.merchant_id
          join orders.order_items oi on oi.order_id = o.id and oi.merchant_id = o.merchant_id
          where g.table_session_id = s.id and g.merchant_id = s.merchant_id
            and oi.status in ('pending', 'preparing', 'ready') and ${isFirstOrderOfNewPhone}
        ) as has_new_phone_order
      from orders.dining_tables d
      left join orders.table_sessions s
        on s.dining_table_id = d.id and s.merchant_id = d.merchant_id and s.status <> 'closed'
      left join lateral (
        select count(*) filter (where i.status = 'pending')::int as pending,
          count(*) filter (where i.status = 'preparing')::int as preparing,
          count(*) filter (where i.status = 'ready')::int as ready,
          count(*) filter (where i.status = 'served')::int as served,
          sum(i.unit_price_cents::bigint * i.quantity)
            filter (where i.status <> 'cancelled') as total_cents,
          max(o.created_at) as last_order_at
        from orders.orders o
        join orders.order_items i on i.order_id = o.id and i.merchant_id = o.merchant_id
        where o.table_session_id = s.id and o.merchant_id = s.merchant_id
      ) i on true
      left join lateral (
        select count(*)::int as waiting from orders.service_tasks t
        where t.table_session_id = s.id and t.merchant_id = s.merchant_id
          and t.status in ('open', 'claimed')
      ) t on true
      where d.merchant_id = ${staff.merchantId} and (d.is_active or s.id is not null)`,
  )
  return {
    server_time: rows[0] ? isoDate(rows[0].server_time) : staff.now,
    currency: staff.currency,
    tables: rows
      .sort((a, b) => naturalOrder(a.label, b.label))
      .map((table) => ({
        id: table.id,
        label: table.label,
        session: table.session_id && {
          id: table.session_id,
          status: table.status,
          payment_method: table.payment_method,
          created_at: isoDate(table.created_at),
          opened_at: isoDate(table.opened_at),
          last_order_at: isoDate(table.last_order_at),
          counts: {
            pending: table.pending,
            preparing: table.preparing,
            ready: table.ready,
            served: table.served,
          },
          // Postgres returns a sum as text.
          total_cents: Number(table.total_cents),
          has_new_phone_order: table.has_new_phone_order,
          waiting_tasks: table.waiting_tasks,
        },
      })),
  }
}

export async function readSession(db: Db, staff: Staff, sessionId: string) {
  const [session] = await queryRows<{
    id: string
    status: LockedSession['status']
    payment_method: 'card' | 'cash' | null
    table_label: string
    created_at: string
    opened_at: string | null
    closed_at: string | null
  }>(
    db,
    sql`
      select s.id, s.status, s.payment_method, d.label as table_label, s.created_at, s.opened_at, s.closed_at
      from orders.table_sessions s
      join orders.dining_tables d on d.id = s.dining_table_id and d.merchant_id = s.merchant_id
      where s.id = ${sessionId} and s.merchant_id = ${staff.merchantId}`,
  )
  if (!session) throw new ApiError(404, 'session_not_found')

  const items = await queryRows<{
    id: string
    order_id: string
    ordered_at: string
    server_time: string
    name: string
    category: 'food' | 'drink' | 'other'
    station: Station
    quantity: number
    unit_price_cents: number
    status: ItemStatus
    notes: string | null
    options: { group_name: string; name: string; price_delta_cents: number }[]
    first_order_of_new_phone: boolean
  }>(
    db,
    sql`
      select i.id, i.order_id, o.created_at as ordered_at, now() as server_time,
        i.name, i.category, i.station, i.quantity, i.unit_price_cents, i.status, i.notes,
        (select coalesce(jsonb_agg(jsonb_build_object('group_name', io.group_name,
            'name', io.name, 'price_delta_cents', io.price_delta_cents)
            order by io.group_name, io.name), '[]')
         from orders.order_item_options io
         where io.order_item_id = i.id and io.merchant_id = i.merchant_id) as options,
        ${isFirstOrderOfNewPhone} as first_order_of_new_phone
      from orders.table_sessions s
      join orders.orders o on o.table_session_id = s.id and o.merchant_id = s.merchant_id
      join orders.session_guests g
        on g.id = o.session_guest_id and g.table_session_id = o.table_session_id
          and g.merchant_id = o.merchant_id
      join orders.order_items i on i.order_id = o.id and i.merchant_id = o.merchant_id
      where s.id = ${sessionId} and s.merchant_id = ${staff.merchantId}
      order by o.created_at, o.id, i.position, i.id`,
  )
  return {
    server_time: items[0] ? isoDate(items[0].server_time) : staff.now,
    currency: staff.currency,
    session: {
      id: session.id,
      status: session.status,
      payment_method: session.payment_method,
      table_label: session.table_label,
      created_at: isoDate(session.created_at),
      opened_at: isoDate(session.opened_at),
      closed_at: isoDate(session.closed_at),
    },
    items: items.map(({ server_time: _, ordered_at, ...item }) => ({
      ...item,
      ordered_at: isoDate(ordered_at),
    })),
    total_cents: items
      .filter((item) => item.status !== 'cancelled')
      .reduce((sum, item) => sum + item.unit_price_cents * item.quantity, 0),
  }
}

/** Confirms that the party is at the table. Kitchen and bar see its items from now on. */
export function confirmSession(db: Db, staff: Staff, sessionId: string) {
  return inTransaction(db, async (tx) => {
    const session = await lockSession(tx, staff, sessionId)
    if (session.status === 'closed') throw new ApiError(409, 'session_closed')
    if (session.status === 'pending') {
      // The real time, not that of the start of this transaction, which may have waited for the
      // lock: phones that joined after this moment are the ones flagged as new.
      await tx.execute(sql`
        update orders.table_sessions set status = 'open', opened_at = clock_timestamp()
        where id = ${sessionId} and merchant_id = ${staff.merchantId}`)
      // Whoever had claimed it, it is recorded as done by the person who confirmed.
      await tx.execute(sql`
        update orders.service_tasks
        set status = 'done', finished_at = now(), claimed_by = ${staff.id},
          claimed_at = case when claimed_by = ${staff.id} then claimed_at else now() end
        where table_session_id = ${sessionId} and merchant_id = ${staff.merchantId}
          and kind = 'confirm_session' and status in ('open', 'claimed')`)
    }
    return { status: 'open' }
  })
}

/** Ends a session that nobody has confirmed, such as an order sent as a joke. */
export function rejectSession(db: Db, staff: Staff, sessionId: string) {
  return inTransaction(db, async (tx) => {
    const session = await lockSession(tx, staff, sessionId)
    const alreadyRejected = session.status === 'closed' && session.opened_at === null
    if (!alreadyRejected) {
      if (session.status !== 'pending') throw new ApiError(409, 'not_pending')
      await endSession(tx, staff, sessionId)
    }
    return { status: 'closed' }
  })
}

/**
 * Takes a group to a free table with everything it has: orders, phones and tasks belong to the
 * session, so they follow it. Joining two groups is not supported.
 */
export function moveSession(db: Db, staff: Staff, sessionId: string, tableId: string) {
  return inTransaction(db, async (tx) => {
    // Before the session, as customers do: nobody can start ordering there meanwhile.
    const [table] = await queryRows<{ label: string; is_active: boolean }>(
      tx,
      sql`
        select label, is_active from orders.dining_tables
        where id = ${tableId} and merchant_id = ${staff.merchantId} for no key update`,
    )
    const session = await lockSession(tx, staff, sessionId)
    if (session.status === 'closed') throw new ApiError(409, 'session_closed')
    if (!table) throw new ApiError(404, 'table_not_found')
    const [current] = await queryRows<{ id: string }>(
      tx,
      sql`
        select id from orders.table_sessions
        where dining_table_id = ${tableId} and merchant_id = ${staff.merchantId}
          and status <> 'closed'`,
    )
    // Already there: a retry.
    if (current?.id !== sessionId) {
      if (current) throw new ApiError(409, 'table_in_use')
      if (!table.is_active) throw new ApiError(404, 'table_not_found')
      await tx.execute(sql`
        update orders.table_sessions set dining_table_id = ${tableId}
        where id = ${sessionId} and merchant_id = ${staff.merchantId}`)
    }
    return { table_label: table.label }
  })
}

/** `cancelItemIds` are the unserved items the waiter has seen and agreed to cancel. */
export function closeSession(db: Db, staff: Staff, sessionId: string, cancelItemIds: string[]) {
  return inTransaction(db, async (tx) => {
    const session = await lockSession(tx, staff, sessionId)
    if (session.status === 'pending') throw new ApiError(409, 'not_confirmed')
    if (session.status !== 'closed') {
      // Read after the lock, to include an order that has just been saved.
      const unserved = await queryRows<{
        id: string
        name: string
        quantity: number
        status: ItemStatus
      }>(
        tx,
        sql`
          select i.id, i.name, i.quantity, i.status from orders.orders o
          join orders.order_items i on i.order_id = o.id and i.merchant_id = o.merchant_id
          where o.table_session_id = ${sessionId} and o.merchant_id = ${staff.merchantId}
            and i.status in ('pending', 'preparing', 'ready')
          order by o.created_at, o.id, i.position, i.id`,
      )
      const accepted = new Set(cancelItemIds)
      if (unserved.some((item) => !accepted.has(item.id))) {
        throw new ApiError(409, 'unserved_items', { items: unserved })
      }
      // Closing is how a bill is finished. Whoever had claimed it, this person has done it.
      await tx.execute(sql`
        update orders.service_tasks
        set status = 'done', finished_at = now(), claimed_by = ${staff.id},
          claimed_at = case when claimed_by = ${staff.id} then claimed_at else now() end
        where table_session_id = ${sessionId} and merchant_id = ${staff.merchantId}
          and kind = 'bill' and status in ('open', 'claimed')`)
      await endSession(tx, staff, sessionId)
    }
    return { status: 'closed' }
  })
}

/** Cancels what was left and closes the session, which must be locked. */
async function endSession(tx: Db, staff: Staff, sessionId: string): Promise<void> {
  await tx.execute(sql`
    update orders.service_tasks set status = 'cancelled', finished_at = now()
    where table_session_id = ${sessionId} and merchant_id = ${staff.merchantId}
      and status in ('open', 'claimed')`)
  await tx.execute(sql`
    update orders.order_items i set status = 'cancelled', cancelled_by = 'staff'
    from orders.orders o
    where o.table_session_id = ${sessionId} and o.merchant_id = ${staff.merchantId}
      and i.order_id = o.id and i.merchant_id = o.merchant_id
      and i.status in ('pending', 'preparing', 'ready')`)
  await tx.execute(sql`
    update orders.table_sessions set status = 'closed', closed_at = now(), closed_by = ${staff.id}
    where id = ${sessionId} and merchant_id = ${staff.merchantId}`)
}
