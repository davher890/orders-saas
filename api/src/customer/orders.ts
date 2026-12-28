import { and, eq, ne } from 'drizzle-orm'
import { alias } from 'drizzle-orm/pg-core'
import type { Currency } from '../currency'
import { inTransaction, type Db } from '../db/client'
import {
  diningTables,
  merchants,
  orderItemOptions,
  orderItems,
  orders,
  serviceTasks,
  sessionGuests,
  tableSessions,
} from '../db/schema'
import { ApiError } from '../errors'
import { withdrawBill } from './bill'
import { priceCart, type MenuChange } from './cart'
import { findProducts, readOrdering } from './menu'
import type { OrderRequest } from './validation'

type Table = { id: string; merchantId: string }

/**
 * Creates an order, opening a pending session if the table has none.
 *
 * The order of the statements matters. The table lock makes first orders, retries and joins
 * of one table run one at a time; the session lock makes closing it wait for this order, or
 * this order see it closed. They must stay separate statements: under READ COMMITTED each
 * one needs a fresh snapshot after the previous lock. Lock order is table, then session, then
 * the merchant, only for its currency: see staff/locks.ts.
 */
export function createOrder(
  db: Db,
  qrToken: string,
  tokenHash: string,
  request: OrderRequest,
): Promise<{
  orderId: string
  created: boolean
  /** The merchant whose staff must be alerted, if this order has opened the session. */
  alert?: string
}> {
  return withLockedTable(db, qrToken, async (tx, table) => {
    const known = await lockSessionOfGuest(tx, table, tokenHash)
    if (known) {
      // Before any other check: a retry gets its order even if the session is now closed.
      const orderId = await findReplay(tx, table, known, request.client_request_id)
      if (orderId) return { orderId, created: false }
      assertOpen(known)
    }
    const activeSessionId = known?.sessionId ?? (await lockActiveSession(tx, table))

    if (!(await readOrdering(tx, table.merchantId)).accepting) {
      throw new ApiError(423, 'not_accepting_orders')
    }
    const currency = await lockCurrency(tx, table)
    const items = await checkCart(tx, table, request, currency)

    const sessionId = activeSessionId ?? (await openSession(tx, table))
    const guestId = known?.guestId ?? (await addGuest(tx, table, sessionId, tokenHash))
    const [order] = await tx
      .insert(orders)
      .values({
        merchantId: table.merchantId,
        tableSessionId: sessionId,
        sessionGuestId: guestId,
        clientRequestId: request.client_request_id,
      })
      .onConflictDoNothing({ target: [orders.tableSessionId, orders.clientRequestId] })
      .returning({ id: orders.id })
    if (!order) throw new ApiError(409, 'request_conflict')

    await insertItems(tx, table, order.id, items)
    await withdrawBill(tx, table.merchantId, sessionId)
    return {
      orderId: order.id,
      created: true,
      ...(activeSessionId ? {} : { alert: table.merchantId }),
    }
  })
}

/** Adds the phone to the table's active session. Never creates a session. */
export function joinSession(db: Db, qrToken: string, tokenHash: string): Promise<void> {
  return withLockedTable(db, qrToken, async (tx, table) => {
    const known = await lockSessionOfGuest(tx, table, tokenHash)
    if (known) return assertOpen(known)

    const sessionId = await lockActiveSession(tx, table)
    if (!sessionId) throw new ApiError(404, 'no_active_session')
    await addGuest(tx, table, sessionId, tokenHash)
  })
}

function withLockedTable<T>(
  db: Db,
  qrToken: string,
  work: (tx: Db, table: Table) => Promise<T>,
): Promise<T> {
  return inTransaction(db, async (tx) => {
    const [table] = await tx
      .select({ id: diningTables.id, merchantId: diningTables.merchantId })
      .from(diningTables)
      .where(and(eq(diningTables.qrToken, qrToken), eq(diningTables.isActive, true)))
      .for('no key update')
    if (!table) throw new ApiError(404, 'table_not_found')
    return work(tx, table)
  })
}

type KnownGuest = NonNullable<Awaited<ReturnType<typeof lockSessionOfGuest>>>

/** The session this phone belongs to, closed or not. */
async function lockSessionOfGuest(tx: Db, table: Table, tokenHash: string) {
  // FOR UPDATE OF needs a name without schema, which Drizzle only writes for aliases.
  const session = alias(tableSessions, 's')
  const [known] = await tx
    .select({
      guestId: sessionGuests.id,
      sessionId: session.id,
      status: session.status,
    })
    .from(sessionGuests)
    .innerJoin(
      session,
      and(
        eq(session.id, sessionGuests.tableSessionId),
        eq(session.merchantId, sessionGuests.merchantId),
      ),
    )
    .where(
      and(eq(sessionGuests.tokenHash, tokenHash), eq(sessionGuests.merchantId, table.merchantId)),
    )
    .for('no key update', { of: session })
  return known
}

async function lockActiveSession(tx: Db, table: Table): Promise<string | undefined> {
  const [session] = await tx
    .select({ id: tableSessions.id })
    .from(tableSessions)
    .where(
      and(
        eq(tableSessions.diningTableId, table.id),
        eq(tableSessions.merchantId, table.merchantId),
        ne(tableSessions.status, 'closed'),
      ),
    )
    .for('no key update')
  return session?.id
}

async function findReplay(tx: Db, table: Table, guest: KnownGuest, clientRequestId: string) {
  const [order] = await tx
    .select({ id: orders.id })
    .from(orders)
    .where(
      and(
        eq(orders.tableSessionId, guest.sessionId),
        eq(orders.sessionGuestId, guest.guestId),
        eq(orders.clientRequestId, clientRequestId),
        eq(orders.merchantId, table.merchantId),
      ),
    )
  return order?.id
}

/**
 * The session may be at another table: the staff have moved the group, and its phones still have
 * the QR of the first one open. What they order goes with their session.
 */
function assertOpen(guest: KnownGuest): void {
  if (guest.status === 'closed') {
    throw new ApiError(410, 'session_closed')
  }
}

/**
 * The currency cannot change until this order is saved, and whoever wants to change it will then
 * see the session. The other changes of the panel do not wait for this, nor this for them.
 */
async function lockCurrency(tx: Db, table: Table): Promise<Currency> {
  const [merchant] = await tx
    .select({ currency: merchants.currency })
    .from(merchants)
    .where(eq(merchants.id, table.merchantId))
    .for('key share')
  return merchant!.currency
}

async function checkCart(tx: Db, table: Table, request: OrderRequest, currency: Currency) {
  const productIds = [...new Set(request.items.map((item) => item.product_id))]
  const products = await findProducts(tx, table.merchantId, productIds)
  const { items, totalCents, changes } = priceCart(request.items, products)

  if (changes.length > 0) {
    throw new ApiError(409, 'menu_changed', { changes, current_total_cents: null })
  }
  if (request.currency && request.currency !== currency) {
    // The same numbers may be worth something else, even if the total is the expected one.
    throw new ApiError(409, 'menu_changed', { changes: [], current_total_cents: totalCents })
  }
  if (totalCents !== request.expected_total_cents) {
    // Only the total is known to differ. With several products there is no way to tell which.
    const [onlyProduct, ...others] = productIds
    const changes: MenuChange[] =
      onlyProduct && others.length === 0
        ? [{ product_id: onlyProduct, reason: 'price_changed' }]
        : []
    throw new ApiError(409, 'menu_changed', { changes, current_total_cents: totalCents })
  }
  return items
}

/** Creates a pending session and the alert that asks staff to confirm it. */
async function openSession(tx: Db, { id, merchantId }: Table): Promise<string> {
  const [session] = await tx
    .insert(tableSessions)
    .values({ merchantId, diningTableId: id })
    .returning({ id: tableSessions.id })
  await tx
    .insert(serviceTasks)
    .values({ merchantId, tableSessionId: session!.id, kind: 'confirm_session' })
  return session!.id
}

async function addGuest(tx: Db, { merchantId }: Table, tableSessionId: string, tokenHash: string) {
  const [guest] = await tx
    .insert(sessionGuests)
    .values({ merchantId, tableSessionId, tokenHash })
    .onConflictDoNothing({ target: sessionGuests.tokenHash })
    .returning({ id: sessionGuests.id })
  // The token is already in use at another merchant, or was used by another request meanwhile.
  if (!guest) throw new ApiError(410, 'session_closed')
  return guest.id
}

async function insertItems(
  tx: Db,
  { merchantId }: Table,
  orderId: string,
  items: ReturnType<typeof priceCart>['items'],
): Promise<void> {
  // Ids are generated here so that the options can refer to their item.
  const rows = items.map((item) => ({ ...item, id: crypto.randomUUID() }))
  await tx.insert(orderItems).values(
    rows.map(({ id, product, unitPriceCents, quantity, notes, position }) => ({
      id,
      merchantId,
      orderId,
      productId: product.id,
      category: product.category,
      station: product.station,
      name: product.nameEs,
      unitPriceCents,
      quantity,
      notes,
      position,
    })),
  )
  const optionRows = rows.flatMap((item) =>
    item.options.map(({ groupName, nameEs, priceDeltaCents }) => ({
      merchantId,
      orderItemId: item.id,
      groupName,
      name: nameEs,
      priceDeltaCents,
    })),
  )
  if (optionRows.length > 0) await tx.insert(orderItemOptions).values(optionRows)
}
