import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { inTransaction, isoDate, queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { lockSessions } from './locks'

export type Station = 'kitchen' | 'bar'
export type ItemStatus = 'pending' | 'preparing' | 'ready' | 'served' | 'cancelled'

/** What a station has to prepare, plus what is ready and still waiting to be taken. */
export async function readStationQueue(db: Db, staff: Staff, station: Station) {
  if (staff.role === 'waiter' && station !== 'bar') throw new ApiError(403, 'forbidden')
  // Sorted by arrival at the station: a table confirmed late goes to the end, instead of
  // pushing in above what is already on the screen.
  const rows = await queryRows<{
    id: string
    order_id: string
    session_id: string
    table_label: string
    arrived_at: string
    server_time: string
    status: ItemStatus
    name: string
    quantity: number
    options: { group_name: string; name: string }[]
    notes: string | null
  }>(
    db,
    sql`
      select i.id, i.order_id, i.status, i.name, i.quantity, i.notes,
        s.id as session_id, d.label as table_label,
        greatest(o.created_at, s.opened_at) as arrived_at, now() as server_time,
        (select coalesce(jsonb_agg(jsonb_build_object('group_name', io.group_name, 'name', io.name)
            order by io.group_name, io.name), '[]')
         from orders.order_item_options io
         where io.order_item_id = i.id and io.merchant_id = i.merchant_id) as options
      from orders.order_items i
      join orders.orders o on o.id = i.order_id and o.merchant_id = i.merchant_id
      join orders.table_sessions s on s.id = o.table_session_id and s.merchant_id = o.merchant_id
      join orders.dining_tables d on d.id = s.dining_table_id and d.merchant_id = s.merchant_id
      where i.merchant_id = ${staff.merchantId} and i.station = ${station}
        and i.status in ('pending', 'preparing', 'ready') and s.status in ('open', 'bill_requested')
      order by arrived_at, o.created_at, o.id, i.position, i.id`,
  )
  return {
    server_time: rows[0] ? isoDate(rows[0].server_time) : staff.now,
    items: rows.map((item) => ({
      id: item.id,
      order_id: item.order_id,
      session_id: item.session_id,
      table_label: item.table_label,
      arrived_at: isoDate(item.arrived_at),
      status: item.status,
      name: item.name,
      quantity: item.quantity,
      options: item.options,
      notes: item.notes,
    })),
  }
}

export function startItems(db: Db, staff: Staff, itemIds: string[]) {
  return changeItems(db, staff, itemIds, async (tx) => {
    await tx.execute(sql`
      update orders.order_items set status = 'preparing'
      where id = any(${sql.param(itemIds)}::uuid[]) and merchant_id = ${staff.merchantId}
        and status = 'pending'`)
  })
}

/**
 * Marks items as ready and adds them to the open delivery of their table and station, creating
 * it if there is none. A delivery somebody has already claimed never grows.
 */
export function markItemsReady(db: Db, staff: Staff, itemIds: string[]) {
  return changeItems(db, staff, itemIds, async (tx) => {
    // The update that changes nothing locks the delivery that already existed and returns its
    // id. If it is claimed at that very moment, Postgres creates another one.
    await tx.execute(sql`
      with target as (
        select i.id, o.table_session_id, i.station from orders.order_items i
        join orders.orders o on o.id = i.order_id and o.merchant_id = i.merchant_id
        where i.id = any(${sql.param(itemIds)}::uuid[]) and i.merchant_id = ${staff.merchantId}
          and i.status in ('pending', 'preparing')
      ), task as (
        insert into orders.service_tasks as t (merchant_id, table_session_id, kind, station)
        select distinct ${staff.merchantId}::uuid, table_session_id, 'deliver', station from target
        order by table_session_id, station
        on conflict (table_session_id, station) where kind = 'deliver' and status = 'open'
        do update set status = t.status
        returning t.id, t.table_session_id, t.station
      )
      update orders.order_items i set status = 'ready', delivery_task_id = task.id
      from target join task using (table_session_id, station)
      where i.id = target.id and i.merchant_id = ${staff.merchantId}`)
  })
}

/** Applies `change` to all the items or to none, and returns their current state. */
function changeItems(
  db: Db,
  staff: Staff,
  itemIds: string[],
  change: (tx: Db) => Promise<void>,
) {
  return inTransaction(db, async (tx) => {
    await lockItems(tx, staff, itemIds)
    await change(tx)
    const rows = await queryRows<{ id: string; status: ItemStatus }>(
      tx,
      sql`
        select id, status from orders.order_items
        where id = any(${sql.param(itemIds)}::uuid[]) and merchant_id = ${staff.merchantId}`,
    )
    const statuses = new Map(rows.map((item) => [item.id, item.status]))
    return { items: itemIds.map((id) => ({ id, status: statuses.get(id) })) }
  })
}

async function lockItems(tx: Db, staff: Staff, itemIds: string[]): Promise<void> {
  const sessions = await queryRows<{ id: string }>(
    tx,
    sql`
      select distinct o.table_session_id as id from orders.order_items i
      join orders.orders o on o.id = i.order_id and o.merchant_id = i.merchant_id
      where i.id = any(${sql.param(itemIds)}::uuid[]) and i.merchant_id = ${staff.merchantId}`,
  )
  await lockSessions(tx, staff, sessions.map((session) => session.id))

  // Items of a table that was never confirmed do not exist for the stations.
  const items = await queryRows<{ station: Station }>(
    tx,
    sql`
      select i.station from orders.order_items i
      join orders.orders o on o.id = i.order_id and o.merchant_id = i.merchant_id
      join orders.table_sessions s on s.id = o.table_session_id and s.merchant_id = o.merchant_id
      where i.id = any(${sql.param(itemIds)}::uuid[]) and i.merchant_id = ${staff.merchantId}
        and s.opened_at is not null`,
  )
  if (items.length < itemIds.length) throw new ApiError(404, 'item_not_found')
  if (staff.role === 'waiter' && items.some((item) => item.station !== 'bar')) {
    throw new ApiError(403, 'forbidden')
  }
}
