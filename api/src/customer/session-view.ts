import { and, asc, eq, isNotNull } from 'drizzle-orm'
import type { Db } from '../db/client'
import {
  diningTables,
  merchants,
  orderItemOptions,
  orderItems,
  orders,
  sessionGuests,
  tableSessions,
} from '../db/schema'
import { ApiError } from '../errors'

/** What a phone sees of its session: the items of every phone at the table. */
export async function readSessionView(db: Db, tokenHash: string) {
  const [session] = await db
    .select({
      id: tableSessions.id,
      merchantId: tableSessions.merchantId,
      guestId: sessionGuests.id,
      status: tableSessions.status,
      paymentMethod: tableSessions.paymentMethod,
      createdAt: tableSessions.createdAt,
      merchantName: merchants.name,
      currency: merchants.currency,
      tableLabel: diningTables.label,
    })
    .from(sessionGuests)
    .innerJoin(
      tableSessions,
      and(
        eq(tableSessions.id, sessionGuests.tableSessionId),
        eq(tableSessions.merchantId, sessionGuests.merchantId),
      ),
    )
    .innerJoin(
      diningTables,
      and(
        eq(diningTables.id, tableSessions.diningTableId),
        eq(diningTables.merchantId, tableSessions.merchantId),
      ),
    )
    .innerJoin(merchants, eq(merchants.id, tableSessions.merchantId))
    .where(eq(sessionGuests.tokenHash, tokenHash))
  if (!session) throw new ApiError(404, 'session_not_found')

  const sessionOrders = await db.query.orders.findMany({
    where: and(eq(orders.tableSessionId, session.id), eq(orders.merchantId, session.merchantId)),
    orderBy: [asc(orders.createdAt), asc(orders.id)],
    with: {
      items: {
        orderBy: asc(orderItems.position),
        with: {
          product: { columns: { nameEn: true } },
          options: { orderBy: [asc(orderItemOptions.groupName), asc(orderItemOptions.name)] },
        },
      },
    },
  })

  const items = sessionOrders.flatMap((order) =>
    order.items.map((item) => ({
      id: item.id,
      order_id: order.id,
      product_id: item.productId,
      // Orders store only the Spanish name; the English one is the product's current name.
      name: { es: item.name, en: item.product.nameEn },
      quantity: item.quantity,
      unit_price_cents: item.unitPriceCents,
      status: item.status,
      category: item.category,
      options: item.options.map((option) => ({
        group_name: option.groupName,
        name: option.name,
        price_delta_cents: option.priceDeltaCents,
      })),
      notes: item.notes,
      mine: order.sessionGuestId === session.guestId,
      created_at: item.createdAt,
    })),
  )
  return {
    session: {
      id: session.id,
      status: session.status,
      payment_method: session.paymentMethod,
      created_at: session.createdAt,
      merchant_name: session.merchantName,
      currency: session.currency,
      table_label: session.tableLabel,
    },
    items,
    total_cents: items
      .filter((item) => item.status !== 'cancelled')
      .reduce((sum, item) => sum + item.unit_price_cents * item.quantity, 0),
  }
}

/**
 * Where to review the venue, for who has just been there: null if their table was rejected, or if
 * the venue has no link.
 */
export async function readReviewUrl(db: Db, tokenHash: string): Promise<string | null> {
  const [row] = await db
    .select({ url: merchants.googleReviewUrl })
    .from(sessionGuests)
    .innerJoin(
      tableSessions,
      and(
        eq(tableSessions.id, sessionGuests.tableSessionId),
        eq(tableSessions.merchantId, sessionGuests.merchantId),
      ),
    )
    .innerJoin(merchants, eq(merchants.id, tableSessions.merchantId))
    .where(and(eq(sessionGuests.tokenHash, tokenHash), isNotNull(tableSessions.openedAt)))
  return row?.url ?? null
}
