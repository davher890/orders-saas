import { Hono } from 'hono'
import { bodyLimit } from 'hono/body-limit'
import { withDb } from '../db/client'
import { ApiError } from '../errors'
import { readMenu } from './menu'
import { createOrder, joinSession } from './orders'
import { readSessionView } from './session-view'
import { parseOrderRequest, parseQrToken, parseTokenHash } from './validation'

/** Routes for the customer's phone. The contract is docs/api.md. */
export const customerRoutes = new Hono<{ Bindings: Env }>()

customerRoutes.get('/t/:qr_token/menu', async (c) => {
  const qrToken = parseQrToken(c)
  const menu = await withDb(c, (db) => readMenu(db, qrToken))
  return c.json(menu, 200, { 'Cache-Control': 'public, max-age=30' })
})

// Twice the size of the largest valid order.
const orderBodyLimit = bodyLimit({
  maxSize: 64 * 1024,
  onError: () => {
    throw new ApiError(400, 'invalid_request')
  },
})

customerRoutes.post('/t/:qr_token/orders', orderBodyLimit, async (c) => {
  const tokenHash = await parseTokenHash(c)
  const qrToken = parseQrToken(c)
  const request = await parseOrderRequest(c)
  return withDb(c, async (db) => {
    const { orderId, created } = await createOrder(db, qrToken, tokenHash, request)
    const view = await readSessionView(db, tokenHash)
    return c.json({ order_id: orderId, view }, created ? 201 : 200)
  })
})

customerRoutes.post('/t/:qr_token/join', async (c) => {
  const tokenHash = await parseTokenHash(c)
  const qrToken = parseQrToken(c)
  return withDb(c, async (db) => {
    await joinSession(db, qrToken, tokenHash)
    return c.json(await readSessionView(db, tokenHash))
  })
})

customerRoutes.get('/session', async (c) => {
  c.header('Cache-Control', 'no-store')
  const tokenHash = await parseTokenHash(c)
  const view = await withDb(c, (db) => readSessionView(db, tokenHash))
  if (view.session.status === 'closed') throw new ApiError(410, 'session_closed')
  return c.json(view)
})
