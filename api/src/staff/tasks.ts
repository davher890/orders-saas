import { sql } from 'drizzle-orm'
import type { Staff, StaffRef } from '../auth/access'
import { inTransaction, isoDate, queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { lockSession } from './locks'
import { isFirstOrderOfNewPhone } from './new-phone'

type Kind = 'confirm_session' | 'deliver' | 'bill'
type Status = 'open' | 'claimed' | 'done' | 'cancelled'

export async function readTaskList(db: Db, staff: Staff) {
  const { serverTime, tasks } = await readLiveTasks(db, staff)
  return {
    server_time: serverTime,
    currency: staff.currency,
    orders_paused_until: staff.ordersPausedUntil,
    tasks,
  }
}

/** The tasks nobody has finished, oldest first, or only the one with `taskId`. */
async function readLiveTasks(db: Db, staff: Staff, taskId?: string) {
  const rows = await queryRows<{
    id: string
    kind: Kind
    station: 'kitchen' | 'bar' | null
    status: Status
    created_at: string
    server_time: string
    session_id: string
    table_label: string
    /** How they want to pay, and what: only for a bill. */
    payment_method: 'card' | 'cash' | null
    total_cents: string | null
    claimed_by: string | null
    /** Null if that account has been deleted. */
    claimed_by_name: string | null
    items: {
      id: string
      name: string
      quantity: number
      options: string[]
      notes: string | null
      first_order_of_new_phone: boolean
    }[]
  }>(
    db,
    sql`
      select t.id, t.kind, t.station, t.status, t.created_at, now() as server_time,
        s.id as session_id, d.label as table_label,
        case when t.kind = 'bill' then s.payment_method end as payment_method,
        case when t.kind = 'bill' then (
          select coalesce(sum(i.unit_price_cents::bigint * i.quantity), 0) from orders.orders o
          join orders.order_items i on i.order_id = o.id and i.merchant_id = o.merchant_id
          where o.table_session_id = s.id and o.merchant_id = s.merchant_id
            and i.status <> 'cancelled') end as total_cents,
        t.claimed_by, sm.display_name as claimed_by_name, x.items
      from orders.service_tasks t
      join orders.table_sessions s on s.id = t.table_session_id and s.merchant_id = t.merchant_id
      join orders.dining_tables d on d.id = s.dining_table_id and d.merchant_id = s.merchant_id
      left join orders.staff_members sm on sm.id = t.claimed_by and sm.merchant_id = t.merchant_id
      cross join lateral (
        select coalesce(jsonb_agg(jsonb_build_object(
            'id', i.id, 'name', i.name, 'quantity', i.quantity, 'notes', i.notes,
            'first_order_of_new_phone', ${isFirstOrderOfNewPhone},
            'options', (
              select coalesce(jsonb_agg(io.name order by io.group_name, io.name), '[]')
              from orders.order_item_options io
              where io.order_item_id = i.id and io.merchant_id = i.merchant_id))
          order by o.created_at, o.id, i.position, i.id), '[]') as items
        from orders.orders o
        join orders.session_guests g
          on g.id = o.session_guest_id and g.table_session_id = o.table_session_id
            and g.merchant_id = o.merchant_id
        join orders.order_items i on i.order_id = o.id and i.merchant_id = o.merchant_id
        where o.table_session_id = t.table_session_id and o.merchant_id = t.merchant_id
          and ((t.kind = 'deliver' and i.delivery_task_id = t.id and i.status = 'ready')
            or (t.kind = 'confirm_session' and i.status = 'pending'))
      ) x
      where t.merchant_id = ${staff.merchantId} and t.status in ('open', 'claimed')
        ${taskId ? sql`and t.id = ${taskId}` : sql``}
      order by t.created_at, t.id`,
  )
  return {
    serverTime: rows[0] ? isoDate(rows[0].server_time) : staff.now,
    tasks: rows.map((task) => ({
      id: task.id,
      kind: task.kind,
      station: task.station,
      status: task.status,
      session_id: task.session_id,
      table_label: task.table_label,
      created_at: isoDate(task.created_at),
      claimed_by: task.claimed_by
        ? { id: task.claimed_by, name: task.claimed_by_name, me: task.claimed_by === staff.id }
        : null,
      payment_method: task.payment_method,
      // Postgres returns a sum as text.
      total_cents: task.total_cents === null ? null : Number(task.total_cents),
      items: task.items,
    })),
  }
}

export function claimTask(db: Db, staff: Staff, taskId: string) {
  return inTransaction(db, async (tx) => {
    // Going off shift waits for this lock, and other claims do not.
    const onShift = await queryRows(
      tx,
      sql`
        select id from orders.staff_members
        where id = ${staff.id} and merchant_id = ${staff.merchantId}
          and is_active and role in ('waiter', 'manager') and on_shift_since is not null
        for share`,
    )
    if (onShift.length === 0) throw new ApiError(409, 'not_on_shift')

    // The condition on 'open' is what lets only one person win.
    const won = await queryRows(
      tx,
      sql`
        update orders.service_tasks
        set status = 'claimed', claimed_by = ${staff.id}, claimed_at = now()
        where id = ${taskId} and merchant_id = ${staff.merchantId} and status = 'open'
        returning id`,
    )
    if (won.length === 0) await assertAlreadyMine(tx, staff, taskId)

    // Read after the claim: an item may have joined the delivery just before it.
    const { tasks } = await readLiveTasks(tx, staff, taskId)
    // Only a retry can get here without the task, if it is being finished at the same time.
    if (!tasks[0]) throw new ApiError(409, 'task_finished')
    return { ...tasks[0], currency: staff.currency }
  })
}

async function assertAlreadyMine(tx: Db, staff: Staff, taskId: string): Promise<void> {
  const [task] = await queryRows<{
    status: Status
    claimed_by: string | null
    display_name: string | null
  }>(
    tx,
    sql`
      select t.status, t.claimed_by, sm.display_name from orders.service_tasks t
      left join orders.staff_members sm on sm.id = t.claimed_by and sm.merchant_id = t.merchant_id
      where t.id = ${taskId} and t.merchant_id = ${staff.merchantId}`,
  )
  if (!task) throw new ApiError(404, 'task_not_found')
  // Released since the attempt to claim it.
  if (task.status === 'open') throw new ApiError(503, 'try_again')
  if (task.status !== 'claimed') throw new ApiError(409, 'task_finished')
  if (task.claimed_by !== staff.id) {
    throw new ApiError(409, 'already_claimed', {
      claimed_by: { id: task.claimed_by, name: task.display_name },
    })
  }
}

export function releaseTask(db: Db, staff: Staff, taskId: string) {
  return inTransaction(db, async (tx) => {
    await lockSessionOfTask(tx, staff, taskId)
    const task = await lockTask(tx, staff, taskId)
    if (task.status === 'done') throw new ApiError(409, 'task_finished')
    if (task.status === 'open') return { task_id: taskId }
    if (task.status === 'cancelled') {
      // A retry of a release that merged it into another delivery, if that one is still open.
      return { task_id: (await findOpenDelivery(tx, staff, taskId)) ?? taskId }
    }
    if (task.claimed_by !== staff.id && staff.role !== 'manager') {
      throw new ApiError(409, 'claimed_by_other')
    }
    return { task_id: await releaseLockedTask(tx, staff, taskId, task.kind) }
  })
}

/** For whoever stops working, with the session locked. False if the task is no longer theirs. */
export async function releaseIfMine(tx: Db, staff: StaffRef, taskId: string): Promise<boolean> {
  const task = await lockTask(tx, staff, taskId)
  if (task.status !== 'claimed' || task.claimed_by !== staff.id) return false
  await releaseLockedTask(tx, staff, taskId, task.kind)
  return true
}

/**
 * Opens a claimed task again and returns the id of the one left open, whose alerts start from the
 * beginning.
 */
async function releaseLockedTask(
  tx: Db,
  staff: StaffRef,
  taskId: string,
  kind: Kind,
): Promise<string> {
  if (kind === 'deliver') {
    // There can be only one open delivery per table and station. If there is one already, it
    // stays, with the older time of the two, and takes the items of this one.
    const [other] = await queryRows<{ id: string }>(
      tx,
      sql`
        update orders.service_tasks o set created_at = least(o.created_at, r.created_at),
          open_since = now(), notify_count = 0, last_notified_at = null
        from orders.service_tasks r
        where r.id = ${taskId} and r.merchant_id = ${staff.merchantId}
          and o.merchant_id = r.merchant_id and o.table_session_id = r.table_session_id
          and o.station = r.station and o.kind = 'deliver' and o.status = 'open'
        returning o.id`,
    )
    if (other) {
      await tx.execute(sql`
        update orders.order_items set delivery_task_id = ${other.id}
        where delivery_task_id = ${taskId} and merchant_id = ${staff.merchantId}
          and status = 'ready'`)
      await tx.execute(sql`
        update orders.service_tasks set status = 'cancelled', finished_at = now()
        where id = ${taskId} and merchant_id = ${staff.merchantId}`)
      return other.id
    }
  }
  await tx.execute(sql`
    update orders.service_tasks set status = 'open', claimed_by = null, claimed_at = null,
      open_since = now(), notify_count = 0, last_notified_at = null
    where id = ${taskId} and merchant_id = ${staff.merchantId}`)
  return taskId
}

/** Finishes a delivery: its items are now served. */
export function completeTask(db: Db, staff: Staff, taskId: string) {
  return inTransaction(db, async (tx) => {
    await lockSessionOfTask(tx, staff, taskId)
    const done = await queryRows(
      tx,
      sql`
        update orders.service_tasks set status = 'done', finished_at = now()
        where id = ${taskId} and merchant_id = ${staff.merchantId}
          and kind = 'deliver' and status = 'claimed'
          and (claimed_by = ${staff.id} or ${staff.role === 'manager'}::boolean)
        returning id`,
    )
    if (done.length === 0) {
      const task = await lockTask(tx, staff, taskId)
      if (task.kind !== 'deliver') throw new ApiError(409, 'wrong_kind')
      if (task.status === 'cancelled') throw new ApiError(409, 'task_finished')
      if (task.status === 'open') throw new ApiError(409, 'not_claimed')
      if (task.status === 'claimed') throw new ApiError(409, 'claimed_by_other')
      return { task_id: taskId }
    }
    await tx.execute(sql`
      update orders.order_items set status = 'served'
      where delivery_task_id = ${taskId} and merchant_id = ${staff.merchantId}
        and status = 'ready'`)
    return { task_id: taskId }
  })
}

async function lockSessionOfTask(tx: Db, staff: Staff, taskId: string): Promise<void> {
  // Read without a lock: a task never changes session.
  const [task] = await queryRows<{ table_session_id: string }>(
    tx,
    sql`
      select table_session_id from orders.service_tasks
      where id = ${taskId} and merchant_id = ${staff.merchantId}`,
  )
  if (!task) throw new ApiError(404, 'task_not_found')
  await lockSession(tx, staff, task.table_session_id)
}

async function lockTask(tx: Db, staff: StaffRef, taskId: string) {
  const [task] = await queryRows<{ status: Status; kind: Kind; claimed_by: string | null }>(
    tx,
    sql`
      select status, kind, claimed_by from orders.service_tasks
      where id = ${taskId} and merchant_id = ${staff.merchantId} for no key update`,
  )
  if (!task) throw new ApiError(404, 'task_not_found')
  return task
}

async function findOpenDelivery(tx: Db, staff: Staff, taskId: string) {
  const [open] = await queryRows<{ id: string }>(
    tx,
    sql`
      select o.id from orders.service_tasks r
      join orders.service_tasks o on o.merchant_id = r.merchant_id
        and o.table_session_id = r.table_session_id and o.station = r.station
      where r.id = ${taskId} and r.merchant_id = ${staff.merchantId}
        and o.kind = 'deliver' and o.status = 'open'`,
  )
  return open?.id
}
