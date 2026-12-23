import { createHash, randomUUID } from 'node:crypto'
import { afterEach, describe, expect, it, vi } from 'vitest'
import {
  line,
  merchantId,
  newToken,
  optionId,
  orderBody,
  productId,
  qr,
  sectionId,
  tableId,
  useTestDatabase,
} from './support'

const { call, connect, query } = useTestDatabase()

const send = (token: string, body: unknown, table = 1) =>
  call('POST', `/v1/t/${qr(table)}/orders`, token, body)
const count = async (table: string) =>
  (await query(`select count(*)::int as n from orders.${table}`))[0].n
const closeSessions = () =>
  query(`update orders.table_sessions set status = 'closed', closed_at = now()`)
const menuChanged = (changes: unknown[], total: number | null) => ({
  error: 'menu_changed',
  changes,
  current_total_cents: total,
})

describe('creating an order', () => {
  it('opens a pending session with server prices, copied options and one alert', async () => {
    const token = newToken()
    const body = orderBody(
      2 * (550 + 100 + 80) + 200 + 170,
      line(10, 2, [11, 10], '  Sin sal 🧂 '),
      line(4, 1, [], '   '),
      line(15, 1, [21]),
    )
    const res = await send(token, body)

    expect(res.status).toBe(201)
    const [order] = await query('select * from orders.orders')
    expect(res.body.order_id).toBe(order.id)
    expect(res.body.view.session).toEqual({
      id: order.table_session_id,
      status: 'pending',
      created_at: expect.stringMatching(/^\d{4}-\d\d-\d\dT[\d:.]+Z$/),
      merchant_name: 'Bar La Gaviota Inventada',
      table_label: 'Terraza 1',
    })
    expect(res.body.view.total_cents).toBe(1830)
    expect(res.body.view.items[0]).toEqual({
      id: expect.any(String),
      order_id: order.id,
      name: { es: 'Bocadillo de tortilla', en: 'Spanish omelette sandwich' },
      quantity: 2,
      unit_price_cents: 730,
      status: 'pending',
      options: [
        { group_name: 'Extras', name: 'Pimiento frito', price_delta_cents: 80 },
        { group_name: 'Extras', name: 'Queso', price_delta_cents: 100 },
      ],
      notes: 'Sin sal 🧂',
      mine: true,
      created_at: expect.stringMatching(/^\d{4}-\d\d-\d\dT[\d:.]+Z$/),
    })
    expect(res.body.view.items[1].notes).toBeNull()

    const stored = await query(
      'select name, category, station, position, merchant_id from orders.order_items order by position',
    )
    expect(stored).toEqual(
      [
        ['Bocadillo de tortilla', 'food', 'kitchen'],
        ['Agua mineral 50 cl', 'drink', 'bar'],
        ['Café', 'drink', 'bar'],
      ].map(([name, category, station], position) => ({
        name,
        category,
        station,
        position,
        merchant_id: merchantId(1),
      })),
    )
    expect(await query('select kind, status from orders.service_tasks')).toEqual([
      { kind: 'confirm_session', status: 'open' },
    ])
    expect(await query('select token_hash from orders.session_guests')).toEqual([
      { token_hash: createHash('sha256').update(token).digest('hex') },
    ])
  })

  it('adds later orders to the same session without another alert', async () => {
    const token = newToken()
    const first = await send(token, orderBody(200, line(4)))
    const second = await send(token, orderBody(220, line(1)))
    expect(second.status).toBe(201)
    expect(second.body.view.session.id).toBe(first.body.view.session.id)
    expect(second.body.view.total_cents).toBe(420)
    expect(await count('service_tasks')).toBe(1)
    expect(await count('session_guests')).toBe(1)
  })

  it('returns 404 for an unknown code or an inactive table', async () => {
    await query('update orders.dining_tables set is_active = false where id = $1', [tableId(2)])
    for (const code of [randomUUID(), qr(2)]) {
      const res = await call('POST', `/v1/t/${code}/orders`, newToken(), orderBody(200, line(4)))
      expect([res.status, res.body]).toEqual([404, { error: 'table_not_found' }])
    }
  })

  it('returns 423 when nobody is on shift', async () => {
    const res = await send(newToken(), orderBody(300, line(16)), 4)
    expect([res.status, res.body]).toEqual([423, { error: 'not_accepting_orders' }])
    expect(await count('table_sessions')).toBe(0)
  })
})

describe('checking the cart against the menu', () => {
  const unavailable = (n: number) => ({ product_id: productId(n), reason: 'unavailable' })
  const optionsChanged = (n: number) => ({ product_id: productId(n), reason: 'options_changed' })

  it.each([
    ['sold out', orderBody(1390, line(8)), [unavailable(8)]],
    ['of another merchant', orderBody(300, line(16)), [unavailable(16)]],
    ['required option missing', orderBody(350, line(2)), [optionsChanged(2)]],
    ['too many options', orderBody(350, line(2, 1, [1, 2])), [optionsChanged(2)]],
    ['option of another product', orderBody(300, line(4, 1, [10])), [optionsChanged(4)]],
    ['extra option of another product', orderBody(650, line(2, 1, [1, 10])), [optionsChanged(2)]],
    [
      'several problems, each product once',
      orderBody(1, line(8), line(4), line(2), line(8), line(2)),
      [unavailable(8), optionsChanged(2)],
    ],
  ])('rejects a product: %s', async (_name, body, changes) => {
    const res = await send(newToken(), body)
    expect([res.status, res.body]).toEqual([409, menuChanged(changes, null)])
    expect(await count('table_sessions')).toBe(0)
  })

  it('rejects removed products, hidden sections and unavailable options', async () => {
    await query('update orders.products set is_active = false where id = $1', [productId(4)])
    await query('update orders.menu_sections set is_active = false where id = $1', [sectionId(4)])
    await query('update orders.options set is_available = false where id = $1', [optionId(10)])
    const res = await send(newToken(), orderBody(1, line(4), line(14), line(10, 1, [10])))
    expect(res.body).toEqual(
      menuChanged([unavailable(4), unavailable(14), optionsChanged(10)], null),
    )
  })

  it('reports the new total when the price changed, and accepts it when confirmed', async () => {
    await query('update orders.products set price_cents = 250 where id = $1', [productId(4)])
    const token = newToken()
    const body = orderBody(400, line(4, 2))
    const rejected = await send(token, body)
    expect([rejected.status, rejected.body]).toEqual([
      409,
      menuChanged([{ product_id: productId(4), reason: 'price_changed' }], 500),
    ])
    // Nothing was stored, so the same request id can be used again.
    expect((await send(token, { ...body, expected_total_cents: 500 })).status).toBe(201)
  })

  it('does not guess which price changed when there are several products', async () => {
    const res = await send(newToken(), orderBody(1, line(4), line(1)))
    expect([res.status, res.body]).toEqual([409, menuChanged([], 420)])
  })
})

describe('retries and concurrency', () => {
  afterEach(() => vi.restoreAllMocks())

  it('returns the original order to a retry whatever has changed since', async () => {
    const token = newToken()
    const body = orderBody(200, line(4))
    const first = await send(token, body)
    const retry = await send(token, body)
    expect(retry.status).toBe(200)
    expect(retry.body).toEqual(first.body)

    await query('update orders.products set price_cents = 999, is_available = false')
    await query('update orders.staff_members set on_shift_since = null')
    await closeSessions()
    const late = await send(token, body)
    expect(late.status).toBe(200)
    expect(late.body.order_id).toBe(first.body.order_id)
    expect(late.body.view.session.status).toBe('closed')
    expect(await count('orders')).toBe(1)
  })

  it('creates one order from 20 identical requests at once', async () => {
    const token = newToken()
    const body = orderBody(750, line(10), line(4))
    const results = await Promise.all(Array.from({ length: 20 }, () => send(token, body)))
    expect(results.map((r) => r.status).sort()).toEqual([...Array(19).fill(200), 201])
    expect(new Set(results.map((r) => r.body.order_id)).size).toBe(1)
    expect([await count('orders'), await count('order_items')]).toEqual([1, 2])
  })

  it('puts two phones that send the first order at once in one session', async () => {
    const results = await Promise.all([
      send(newToken(), orderBody(200, line(4))),
      send(newToken(), orderBody(220, line(1))),
    ])
    expect(results.map((r) => r.status)).toEqual([201, 201])
    expect(results[0]!.body.view.session.id).toBe(results[1]!.body.view.session.id)
    expect(await count('table_sessions')).toBe(1)
    expect(await count('session_guests')).toBe(2)
    expect(await query('select kind from orders.service_tasks')).toEqual([
      { kind: 'confirm_session' },
    ])
  })

  it('returns 409 when another phone already used the request id', async () => {
    const body = orderBody(200, line(4))
    await send(newToken(), body)
    const res = await send(newToken(), body)
    expect([res.status, res.body]).toEqual([409, { error: 'request_conflict' }])
    expect([await count('orders'), await count('session_guests')]).toEqual([1, 1])
  })

  it('returns 503 when the table stays locked, and the retry works', async () => {
    const log = vi.spyOn(console, 'error').mockImplementation(() => {})
    const token = newToken()
    const body = orderBody(200, line(4))
    const blocker = await connect()
    try {
      await blocker.query('begin')
      await blocker.query('select 1 from orders.dining_tables where id = $1 for update', [
        tableId(1),
      ])
      const res = await send(token, body)
      expect([res.status, res.body]).toEqual([503, { error: 'try_again' }])
    } finally {
      await blocker.end()
    }
    expect((await send(token, body)).status).toBe(201)
    const logged = JSON.stringify(log.mock.calls)
    expect(logged).toContain('55P03')
    expect(logged).not.toContain(qr(1))
  })

  it('returns 503 when the connection breaks halfway, and stores nothing', async () => {
    vi.spyOn(console, 'error').mockImplementation(() => {})
    const token = newToken()
    const body = orderBody(200, line(4))
    const blocker = await connect()
    try {
      await blocker.query('begin')
      await blocker.query('lock table orders.order_items in exclusive mode')
      const pending = send(token, body)
      await vi.waitFor(async () => {
        const killed = await query(`
          select pg_terminate_backend(pid) from pg_stat_activity
          where datname = current_database() and wait_event_type = 'Lock'`)
        expect(killed).toHaveLength(1)
      })
      const res = await pending
      expect([res.status, res.body]).toEqual([503, { error: 'try_again' }])
    } finally {
      await blocker.end()
    }
    expect(await count('table_sessions')).toBe(0)
    expect((await send(token, body)).status).toBe(201)
  })

  it('waits for a close in progress and then rejects the order', async () => {
    const token = newToken()
    await send(token, orderBody(200, line(4)))
    const staff = await connect()
    try {
      await staff.query('begin')
      await staff.query(`update orders.table_sessions set status = 'closed', closed_at = now()`)
      const pending = send(token, orderBody(200, line(4)))
      await new Promise((resolve) => setTimeout(resolve, 200))
      await staff.query('commit')
      expect((await pending).status).toBe(410)
    } finally {
      await staff.end()
    }
    expect(await count('orders')).toBe(1)
  })
})

describe('tokens', () => {
  it('returns 410 to a new order once the session is closed; a new token starts again', async () => {
    const token = newToken()
    const first = await send(token, orderBody(200, line(4)))
    await closeSessions()
    const res = await send(token, orderBody(200, line(4)))
    expect([res.status, res.body]).toEqual([410, { error: 'session_closed' }])

    const fresh = await send(newToken(), orderBody(200, line(4)))
    expect(fresh.status).toBe(201)
    expect(fresh.body.view.session.id).not.toBe(first.body.view.session.id)
    expect(fresh.body.view.items).toHaveLength(1)
  })

  it('returns 410 to the token of another table', async () => {
    const token = newToken()
    await send(token, orderBody(200, line(4)))
    const res = await send(token, orderBody(200, line(4)), 2)
    expect([res.status, res.body]).toEqual([410, { error: 'session_closed' }])
    expect(await count('table_sessions')).toBe(1)
  })

  it('returns 410 to the token of a table of another merchant', async () => {
    await query(
      `insert into orders.staff_members (merchant_id, user_id, display_name, role, on_shift_since)
       select $1, user_id, 'Test', 'manager', now() from orders.staff_members
       on conflict (merchant_id, user_id) do nothing`,
      [merchantId(2)],
    )
    const token = newToken()
    await send(token, orderBody(200, line(4)))
    const res = await send(token, orderBody(300, line(16)), 4)
    expect([res.status, res.body]).toEqual([410, { error: 'session_closed' }])
    // The transaction had already created the session and its alert: all rolled back.
    expect([await count('table_sessions'), await count('service_tasks')]).toEqual([1, 1])
    await query('delete from orders.staff_members where merchant_id = $1', [merchantId(2)])
  })
})
