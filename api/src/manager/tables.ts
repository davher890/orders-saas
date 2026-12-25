import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { queryRows, violates, type Db } from '../db/client'
import { ApiError } from '../errors'
import { naturalOrder } from '../natural-order'
import { asManager } from './lock'

const MAX_ACTIVE_TABLES = 200

export type ManagedTable = {
  id: string
  label: string
  qr_token: string
  is_active: boolean
  session_status: 'pending' | 'open' | 'bill_requested' | null
}

/** Includes the retired ones, which can be restored. */
export async function readManagedTables(db: Db, staff: Staff) {
  return { tables: await findTables(db, staff) }
}

async function findTables(db: Db, staff: Staff, tableId?: string): Promise<ManagedTable[]> {
  const tables = await queryRows<ManagedTable>(
    db,
    sql`
      select d.id, d.label, d.qr_token, d.is_active, s.status as session_status
      from orders.dining_tables d
      left join orders.table_sessions s
        on s.dining_table_id = d.id and s.merchant_id = d.merchant_id and s.status <> 'closed'
      where d.merchant_id = ${staff.merchantId} ${tableId ? sql`and d.id = ${tableId}` : sql``}
      order by d.is_active desc, d.created_at, d.id`,
  )
  return tables.sort((a, b) => naturalOrder(a.label, b.label))
}

async function findTable(tx: Db, staff: Staff, tableId: string): Promise<ManagedTable> {
  const [table] = await findTables(tx, staff, tableId)
  if (!table) throw new ApiError(404, 'table_not_found')
  return table
}

/** Skips the labels already in use, so a retry creates nothing. */
export function createTables(db: Db, staff: Staff, labels: string[]) {
  return asManager(db, staff, async (tx) => {
    const param = sql`${sql.param(labels)}::text[]`
    const [total] = await queryRows<{ n: string }>(
      tx,
      sql`
        select (select count(*) from orders.dining_tables
            where merchant_id = ${staff.merchantId} and is_active)
          + (select count(*) from unnest(${param}) l where not exists (
              select 1 from orders.dining_tables
              where merchant_id = ${staff.merchantId} and is_active and label = l)) as n`,
    )
    if (Number(total!.n) > MAX_ACTIVE_TABLES) throw new ApiError(409, 'too_many_tables')

    const rows = await queryRows<Pick<ManagedTable, 'id' | 'label' | 'qr_token'>>(
      tx,
      sql`
        insert into orders.dining_tables (merchant_id, label)
        select ${staff.merchantId}::uuid, l from unnest(${param}) l
        on conflict (merchant_id, label) where is_active do nothing
        returning id, label, qr_token`,
    )
    const created = new Map(rows.map((table) => [table.label, table]))
    return {
      created: [...created.values()].map(
        (table): ManagedTable => ({ ...table, is_active: true, session_status: null }),
      ),
      existing: labels.filter((label) => !created.has(label)),
    }
  })
}

export function renameTable(
  db: Db,
  staff: Staff,
  { id, label }: { id: string; label: string },
): Promise<ManagedTable> {
  return changeLabels(db, staff, async (tx) => {
    await tx.execute(sql`
      update orders.dining_tables set label = ${label}
      where id = ${id} and merchant_id = ${staff.merchantId}`)
    return findTable(tx, staff, id)
  })
}

export function retireTable(db: Db, staff: Staff, tableId: string): Promise<ManagedTable> {
  return asManager(db, staff, async (tx) => {
    await lockTable(tx, staff, tableId)
    // After the lock and in its own statement, to see an order that has just been saved.
    const sessions = await queryRows(
      tx,
      sql`
        select 1 from orders.table_sessions
        where dining_table_id = ${tableId} and merchant_id = ${staff.merchantId}
          and status <> 'closed'`,
    )
    if (sessions.length > 0) throw new ApiError(409, 'table_in_use')
    await setTableActive(tx, staff, tableId, false)
    return findTable(tx, staff, tableId)
  })
}

/** Keeps its QR, so the printed one works again. */
export function restoreTable(db: Db, staff: Staff, tableId: string): Promise<ManagedTable> {
  return changeLabels(db, staff, async (tx) => {
    await lockTable(tx, staff, tableId)
    const [others] = await queryRows<{ n: number }>(
      tx,
      sql`
        select count(*)::int as n from orders.dining_tables
        where merchant_id = ${staff.merchantId} and is_active and id <> ${tableId}`,
    )
    if (others!.n >= MAX_ACTIVE_TABLES) throw new ApiError(409, 'too_many_tables')
    await setTableActive(tx, staff, tableId, true)
    return findTable(tx, staff, tableId)
  })
}

/** The app sends the QR it is replacing, so that a retry does not replace the new one too. */
export function renewQr(
  db: Db,
  staff: Staff,
  { id, current }: { id: string; current: string },
): Promise<ManagedTable> {
  return asManager(db, staff, async (tx) => {
    await tx.execute(sql`
      update orders.dining_tables set qr_token = gen_random_uuid()
      where id = ${id} and merchant_id = ${staff.merchantId} and qr_token = ${current}`)
    return findTable(tx, staff, id)
  })
}

async function lockTable(tx: Db, staff: Staff, tableId: string): Promise<void> {
  const tables = await queryRows(
    tx,
    sql`
      select id from orders.dining_tables
      where id = ${tableId} and merchant_id = ${staff.merchantId} for no key update`,
  )
  if (tables.length === 0) throw new ApiError(404, 'table_not_found')
}

async function setTableActive(tx: Db, staff: Staff, tableId: string, active: boolean) {
  await tx.execute(sql`
    update orders.dining_tables set is_active = ${active}
    where id = ${tableId} and merchant_id = ${staff.merchantId}`)
}

/** `asManager`, for changes that can give an active table the label of another. */
async function changeLabels<T>(db: Db, staff: Staff, work: (tx: Db) => Promise<T>): Promise<T> {
  try {
    return await asManager(db, staff, work)
  } catch (err) {
    if (violates(err, 'dining_tables_active_label_idx')) throw new ApiError(409, 'label_taken')
    throw err
  }
}
