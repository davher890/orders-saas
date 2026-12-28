import { Hono } from 'hono'
import { withDb } from '../db/client'
import { ApiError } from '../errors'
import { announceOpenTask } from '../push/alerts'
import { limitBody, parseId } from '../validation'
import { requestBill } from './bill'
import { readMenu, readPhoto } from './menu'
import { createOrder, joinSession } from './orders'
import { readReviewUrl, readSessionView } from './session-view'
import { parseBillRequest, parseOrderRequest, parseQrToken, parseTokenHash } from './validation'

/** Routes for the customer's phone. The contract is docs/api.md. */
export const customerRoutes = new Hono<{ Bindings: Env }>()

customerRoutes.get('/t/:qr_token/menu', async (c) => {
  const qrToken = parseQrToken(c)
  const menu = await withDb(c, (db) => readMenu(db, qrToken))
  return c.json(menu, 200, { 'Cache-Control': 'public, max-age=30' })
})

customerRoutes.get('/photos/:id', async (c) => {
  const id = parseId(c)
  const image = await withDb(c, (db) => readPhoto(db, id))
  return c.body(new Uint8Array(image), 200, {
    'Content-Type': 'image/jpeg',
    'X-Content-Type-Options': 'nosniff',
    // Another photo has another id.
    'Cache-Control': 'public, max-age=31536000, immutable',
  })
})

customerRoutes.post('/t/:qr_token/orders', limitBody, async (c) => {
  const tokenHash = await parseTokenHash(c)
  const qrToken = parseQrToken(c)
  const request = await parseOrderRequest(c)
  return withDb(c, async (db) => {
    const { orderId, created, alert } = await createOrder(db, qrToken, tokenHash, request)
    if (alert) announceOpenTask(c, alert)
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
  return withDb(c, async (db) => {
    const view = await readSessionView(db, tokenHash)
    if (view.session.status === 'closed') {
      throw new ApiError(410, 'session_closed', { review_url: await readReviewUrl(db, tokenHash) })
    }
    return c.json(view)
  })
})

customerRoutes.post('/session/bill', limitBody, async (c) => {
  const tokenHash = await parseTokenHash(c)
  const { payment_method } = await parseBillRequest(c)
  return withDb(c, async (db) => {
    const alert = await requestBill(db, tokenHash, payment_method)
    if (alert) announceOpenTask(c, alert)
    return c.json(await readSessionView(db, tokenHash))
  })
})
