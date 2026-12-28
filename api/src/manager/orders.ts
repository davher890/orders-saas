import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { isoDate, queryRows, type Db } from '../db/client'
import type { ItemStatus, Station } from '../staff/items'
import type { HistoryQuery } from './validation'

const PAGE_SIZE = 30

type SessionRow = {
  id: string
  status: 'pending' | 'open' | 'bill_requested' | 'closed'
  table_label: string
  created_at: string
  opened_at: string | null
  closed_at: string | null
  confirmed_at: string | null
  confirmed_by_name: string | null
  closed_by_name: string | null
  total_cents: string
  server_time: string
  items: {
    id: string
    order_id: string
    ordered_at: string
    served_at: string | null
    name: string
    station: Station
    quantity: number
    unit_price_cents: number
    status: ItemStatus
    notes: string | null
    options: { group_name: string; name: string; price_delta_cents: number }[]
  }[]
}

const SESSION_COLUMNS = sql`
  s.id, s.status, d.label as table_label, s.created_at, s.opened_at, s.closed_at,
  c.finished_at as confirmed_at, confirmer.display_name as confirmed_by_name,
  closer.display_name as closed_by_name, now() as server_time,
  coalesce(x.total_cents, 0) as total_cents, coalesce(x.items, '[]') as items`

/** Everything about the sessions `s` of the query it is added to. */
const SESSION_JOINS = sql`
  join orders.dining_tables d on d.id = s.dining_table_id and d.merchant_id = s.merchant_id
  left join orders.service_tasks c on c.table_session_id = s.id and c.merchant_id = s.merchant_id
    and c.kind = 'confirm_session' and c.status = 'done'
  left join orders.staff_members confirmer
    on confirmer.id = c.claimed_by and confirmer.merchant_id = c.merchant_id
  left join orders.staff_members closer
    on closer.id = s.closed_by and closer.merchant_id = s.merchant_id
  left join lateral (
    select sum(i.unit_price_cents::bigint * i.quantity)
        filter (where i.status <> 'cancelled') as total_cents,
      jsonb_agg(jsonb_build_object(
        'id', i.id, 'order_id', o.id, 'ordered_at', o.created_at, 'name', i.name,
        'station', i.station, 'quantity', i.quantity, 'unit_price_cents', i.unit_price_cents,
        'status', i.status, 'notes', i.notes,
        'served_at', case when i.status = 'served' then t.finished_at end,
        'options', (select coalesce(jsonb_agg(jsonb_build_object('group_name', io.group_name,
            'name', io.name, 'price_delta_cents', io.price_delta_cents)
            order by io.group_name, io.name), '[]')
          from orders.order_item_options io
          where io.order_item_id = i.id and io.merchant_id = i.merchant_id))
        order by o.created_at, o.id, i.position, i.id) as items
    from orders.orders o
    join orders.order_items i on i.order_id = o.id and i.merchant_id = o.merchant_id
    left join orders.service_tasks t on t.id = i.delivery_task_id and t.merchant_id = i.merchant_id
    where o.table_session_id = s.id and o.merchant_id = s.merchant_id
  ) x on true`

export async function readActiveOrders(db: Db, staff: Staff) {
  const rows = await queryRows<SessionRow>(
    db,
    sql`
      select ${SESSION_COLUMNS}
      from orders.table_sessions s ${SESSION_JOINS}
      where s.merchant_id = ${staff.merchantId} and s.status <> 'closed'
      order by s.created_at, s.id`,
  )
  return {
    server_time: rows[0] ? isoDate(rows[0].server_time) : staff.now,
    currency: staff.currency,
    sessions: rows.map(toOrderSession),
  }
}

/** Closed sessions, by the day in Spain on which they were closed. */
export async function readOrderHistory(db: Db, staff: Staff, { day, cursor }: HistoryQuery) {
  // The position is text made by Postgres: a JavaScript date would lose the microseconds, and
  // the next page would skip sessions. One row more than the page tells whether there is another.
  const rows = await queryRows<SessionRow & { position: string }>(
    db,
    sql`
      select ${SESSION_COLUMNS},
        to_char(s.closed_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as position
      from (
        select * from orders.table_sessions
        where merchant_id = ${staff.merchantId} and status = 'closed'
          and (${day}::date is null or (
            closed_at >= ${day}::date::timestamp at time zone 'Europe/Madrid'
            and closed_at < (${day}::date + 1)::timestamp at time zone 'Europe/Madrid'))
          and (${cursor?.closedAt ?? null}::timestamptz is null or (closed_at, id)
            < (${cursor?.closedAt ?? null}::timestamptz, ${cursor?.id ?? null}::uuid))
        order by closed_at desc, id desc limit ${PAGE_SIZE + 1}
      ) s ${SESSION_JOINS}
      order by s.closed_at desc, s.id desc`,
  )
  const page = rows.slice(0, PAGE_SIZE)
  const last = page.at(-1)
  return {
    currency: staff.currency,
    sessions: page.map(toOrderSession),
    next_cursor:
      last && rows.length > PAGE_SIZE
        ? Buffer.from(`${last.position}|${last.id}`).toString('base64url')
        : null,
  }
}

const toOrderSession = (session: SessionRow) => ({
  id: session.id,
  status: session.status,
  table_label: session.table_label,
  created_at: isoDate(session.created_at),
  confirmed_at: isoDate(session.confirmed_at),
  confirmed_by_name: session.confirmed_by_name,
  closed_at: isoDate(session.closed_at),
  closed_by_name: session.closed_by_name,
  rejected: session.status === 'closed' && session.opened_at === null,
  // Postgres returns a sum as text.
  total_cents: Number(session.total_cents),
  items: session.items.map((item) => ({
    ...item,
    ordered_at: isoDate(item.ordered_at),
    served_at: isoDate(item.served_at),
  })),
})
