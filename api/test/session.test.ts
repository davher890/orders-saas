import { randomUUID } from 'node:crypto'
import { describe, expect, it } from 'vitest'
import { line, newToken, orderBody, productId, qr, useTestDatabase } from './support'

const { call, query } = useTestDatabase()

const send = (token: string, body: unknown, table = 1) =>
  call('POST', `/v1/t/${qr(table)}/orders`, token, body)
const join = (token: string, table = 1) => call('POST', `/v1/t/${qr(table)}/join`, token)
const session = (token: string) => call('GET', '/v1/session', token)
const closeSessions = () =>
  query(`update orders.table_sessions set status = 'closed', closed_at = now()`)

describe('POST /v1/t/:qr_token/join', () => {
  it('joins the active session once, however often it is called', async () => {
    const host = newToken()
    await send(host, orderBody(200, line(4)))
    const guest = newToken()
    const results = [await join(guest), ...(await Promise.all([join(guest), join(guest)]))]
    for (const res of results) {
      expect(res.status).toBe(200)
      expect(res.body.items.map((i: any) => i.mine)).toEqual([false])
    }
    expect((await join(host)).body.items[0].mine).toBe(true)
    expect(await query('select 1 from orders.session_guests')).toHaveLength(2)
  })

  it('works with nobody on shift', async () => {
    await send(newToken(), orderBody(200, line(4)))
    await query('update orders.staff_members set on_shift_since = null')
    expect((await join(newToken())).status).toBe(200)
  })

  it('creates nothing when there is no active session', async () => {
    const empty = await join(newToken())
    expect([empty.status, empty.body]).toEqual([404, { error: 'no_active_session' }])
    await send(newToken(), orderBody(200, line(4)))
    await closeSessions()
    expect((await join(newToken())).status).toBe(404)
    expect(await query('select 1 from orders.session_guests')).toHaveLength(1)
  })

  it('rejects unknown tables and closed sessions', async () => {
    const unknown = await call('POST', `/v1/t/${randomUUID()}/join`, newToken())
    expect([unknown.status, unknown.body]).toEqual([404, { error: 'table_not_found' }])

    const token = newToken()
    await send(token, orderBody(200, line(4)))
    // Its session goes with it, whatever QR of the merchant it uses.
    const other = await join(token, 2)
    expect([other.status, other.body.session.table_label]).toEqual([200, 'Terraza 1'])
    await closeSessions()
    expect((await join(token)).status).toBe(410)
  })
})

describe('GET /v1/session', () => {
  it('shows the items of every phone in cart order and leaves cancelled ones out of the total', async () => {
    const [one, two] = [newToken(), newToken()]
    await send(one, orderBody(200 + 220 + 550, line(13), line(4), line(1)))
    await send(two, orderBody(2 * 450 + 700, line(14, 2), line(9)))
    await query(
      `update orders.order_items set status = 'cancelled', cancelled_by = 'guest' where product_id = $1`,
      [productId(4)],
    )
    const res = await session(two)

    expect(res.status).toBe(200)
    expect(res.headers.get('Cache-Control')).toBe('no-store')
    expect(res.body.items.map((i: any) => [i.name.es, i.status, i.mine])).toEqual([
      ['Tarta de queso', 'pending', false],
      ['Agua mineral 50 cl', 'cancelled', false],
      ['Caña de cerveza', 'pending', false],
      ['Sorbete de limón', 'pending', true],
      ['Pimientos de Padrón', 'pending', true],
    ])
    expect(res.body.total_cents).toBe(970 - 200 + 1600)
  })

  it('keeps the ordered price when the menu changes', async () => {
    const token = newToken()
    await send(token, orderBody(200, line(4)))
    await query('update orders.products set price_cents = 999')
    expect((await session(token)).body.total_cents).toBe(200)
  })

  it('returns 404 for an unused token and 410 once closed', async () => {
    const token = newToken()
    const unused = await session(token)
    expect([unused.status, unused.body]).toEqual([404, { error: 'session_not_found' }])
    expect(unused.headers.get('Cache-Control')).toBe('no-store')
    await send(token, orderBody(200, line(4)))
    await closeSessions()
    const closed = await session(token)
    expect([closed.status, closed.body]).toEqual([410, { error: 'session_closed', review_url: null }])
  })

  it('never shows the items of another table or merchant', async () => {
    const [one, two, other] = [newToken(), newToken(), newToken()]
    await send(one, orderBody(200, line(4)))
    await send(two, orderBody(220, line(1)), 2)
    // Merchant 2 has nobody on shift, so its session is created directly.
    await query(`
      insert into orders.table_sessions (merchant_id, dining_table_id)
      select merchant_id, id from orders.dining_tables where label = 'Mesa 1'`)
    const joined = await join(other, 4)

    expect((await session(one)).body.items.map((i: any) => i.name.es)).toEqual([
      'Agua mineral 50 cl',
    ])
    expect((await session(two)).body.items.map((i: any) => i.name.es)).toEqual(['Caña de cerveza'])
    expect(joined.body.items).toEqual([])
    expect((await session(other)).body.session.merchant_name).toBe('Cafetería Luna Ficticia')
    expect((await join(one, 4)).status).toBe(410)
  })
})
