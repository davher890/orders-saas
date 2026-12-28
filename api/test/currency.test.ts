import { randomUUID } from 'node:crypto'
import { afterEach, describe, expect, it } from 'vitest'
import { CURRENCIES, type Currency } from '../src/currency'
import { answer, refusal, useStaffApi, type Person } from './staff-support'
import { line, merchantId, newToken, orderBody, productId, qr } from './support'

const { as, call, connect, expectConsistent, newMerchant, query, seat, tasks, tokenOf } =
  useStaffApi()

const INVALID = refusal(400, 'invalid_request')
const OPEN = refusal(409, 'tables_open')

afterEach(async () => {
  await expectConsistent()
  await query(`update orders.merchants set currency = 'EUR'`)
})

const manage = (method: string, path: string, body?: unknown, who: Person = 'manager') =>
  call(method, `/v1/manager${path}`, tokenOf(who), body, merchantId(1))
const change = (currency: unknown, who?: Person) =>
  manage('PUT', '/merchant/currency', { currency }, who)
const current = async () =>
  (await query('select currency from orders.merchants where id = $1', [merchantId(1)]))[0].currency
/** One bottle of water, of 200 cents. */
const orderWater = (body: object = {}, { token = newToken(), table = 1 } = {}) =>
  call('POST', `/v1/t/${qr(table)}/orders`, token, { ...orderBody(200, line(4)), ...body })
const stale = (total: number) => [
  409,
  { error: 'menu_changed', changes: [], current_total_cents: total },
]
const close = (sessionId: string, cancel_item_ids: string[]) =>
  as('waiter', 'POST', `/sessions/${sessionId}/close`, { cancel_item_ids })

describe('changing the currency', () => {
  it('accepts each one, and only touches this merchant', async () => {
    for (const code of [...CURRENCIES].reverse()) {
      expect(answer(await change(code))).toEqual([200, { currency: code }])
      expect((await manage('GET', '/merchant')).body).toEqual({
        name: 'Bar La Gaviota Inventada',
        google_review_url: null,
        currency: code,
      })
    }
    await change('MXN')
    const others = await query('select distinct currency from orders.merchants where id <> $1', [
      merchantId(1),
    ])
    expect(others).toEqual([{ currency: 'EUR' }])
  })

  it.each<[string, unknown]>([
    ['another code', { currency: 'GBP' }],
    ['lowercase', { currency: 'usd' }],
    ['null', { currency: null }],
    ['nothing', {}],
    ['another field', { currency: 'USD', name: 'X' }],
  ])('refuses %s', async (_name, body) => {
    expect(answer(await manage('PUT', '/merchant/currency', body))).toEqual(INVALID)
    expect(await current()).toBe('EUR')
  })

  it('is only for its managers', async () => {
    for (const who of ['waiter', 'station'] as const) {
      expect(answer(await change('USD', who))).toEqual(refusal(403, 'forbidden'))
    }
    // A manager, but of another merchant.
    const other = await newMerchant()
    expect(
      answer(
        await call('PUT', '/v1/manager/merchant/currency', other.manager.token, { currency: 'USD' }, merchantId(1)),
      ),
    ).toEqual(refusal(403, 'not_staff'))
    expect(await current()).toBe('EUR')
  })

  it('waits until every table is closed, except to set the same one', async () => {
    const { customer, sessionId, itemIds } = await seat([4], { confirmed: false })
    const refused = async () => {
      expect(answer(await change('USD'))).toEqual(OPEN)
      expect(answer(await change('EUR'))).toEqual([200, { currency: 'EUR' }])
    }
    await refused()
    await as('waiter', 'POST', `/sessions/${sessionId}/confirm`)
    await refused()
    await call('POST', '/v1/session/bill', customer, { payment_method: 'card' })
    await refused()
    expect((await close(sessionId, itemIds)).status).toBe(200)
    expect(answer(await change('USD'))).toEqual([200, { currency: 'USD' }])
  })

  it('does not mind the tables of other merchants', async () => {
    const bar = await newMerchant()
    await seat([4])
    expect(
      answer(await bar.manager.call('PUT', '/manager/merchant/currency', { currency: 'PEN' })),
    ).toEqual([200, { currency: 'PEN' }])
  })
})

describe('the currency is in', () => {
  it('everything the customer sees', async () => {
    await change('CLP')
    const { body: menu } = await call('GET', `/v1/t/${qr(1)}/menu`)
    expect(menu.merchant).toEqual({ name: 'Bar La Gaviota Inventada', currency: 'CLP' })

    const token = newToken()
    const ordered = await orderWater({ currency: 'CLP' }, { token })
    expect([ordered.status, ordered.body.view.session.currency]).toEqual([201, 'CLP'])
    await as('waiter', 'POST', `/sessions/${ordered.body.view.session.id}/confirm`)
    for (const res of [
      await call('GET', '/v1/session', token),
      await call('POST', `/v1/t/${qr(1)}/join`, newToken()),
      await call('POST', '/v1/session/bill', token, { payment_method: 'cash' }),
    ]) {
      expect([res.status, res.body.session.currency]).toEqual([200, 'CLP'])
    }
  })

  it('everything with amounts that the staff sees', async () => {
    await change('ARS')
    const { customer, sessionId, itemIds } = await seat([4])
    await call('POST', '/v1/session/bill', customer, { payment_method: 'cash' })
    const [bill] = await tasks()
    for (const res of [
      await as('station', 'GET', '/me'),
      await as('waiter', 'GET', '/tables'),
      await as('waiter', 'GET', `/sessions/${sessionId}`),
      await as('waiter', 'GET', '/tasks'),
      await as('waiter', 'POST', `/tasks/${bill.id}/claim`),
      await manage('GET', '/menu'),
      await manage('GET', '/orders/active'),
      await manage('GET', '/orders/history'),
      await manage('GET', '/stats'),
    ]) {
      expect([res.status, res.body.currency]).toEqual([200, 'ARS'])
    }

    // What was sold before is then shown in the new one, with the same numbers.
    await close(sessionId, itemIds)
    await change('EUR')
    const { body } = await manage('GET', '/orders/history')
    expect([body.currency, body.sessions[0].items[0].unit_price_cents]).toEqual(['EUR', 200])
  })
})

describe('an order', () => {
  it('is refused if it was made in another currency, even with the same total', async () => {
    await change('USD')
    expect(answer(await orderWater({ currency: 'EUR' }))).toEqual(stale(200))
    // Also with a total that has changed: the currency is what must be seen again.
    expect(answer(await orderWater({ currency: 'EUR', expected_total_cents: 1 }))).toEqual(stale(200))
    expect(await query('select id from orders.table_sessions')).toEqual([])
    expect((await orderWater({ currency: 'USD' })).status).toBe(201)
  })

  it('still says what cannot be ordered', async () => {
    await change('USD')
    const missing = randomUUID()
    const items = [{ product_id: missing, quantity: 1 }]
    expect(answer(await orderWater({ currency: 'EUR', items }))).toEqual([
      409,
      {
        error: 'menu_changed',
        changes: [{ product_id: missing, reason: 'unavailable' }],
        current_total_cents: null,
      },
    ])
  })

  it('is accepted without it, from an old version', async () => {
    await change('USD')
    expect((await orderWater()).status).toBe(201)
  })

  it.each(['GBP', '', null])('is refused with the code %j', async (currency) => {
    expect(answer(await orderWater({ currency }))).toEqual(INVALID)
  })

  it('is found by a retry after the currency has changed', async () => {
    const token = newToken()
    const body = { client_request_id: randomUUID(), currency: 'EUR' }
    const { body: first } = await orderWater(body, { token })
    const { id } = first.view.session
    expect((await as('waiter', 'POST', `/sessions/${id}/reject`)).status).toBe(200)
    expect((await change('USD')).status).toBe(200)
    const again = await orderWater(body, { token })
    expect([again.status, again.body.order_id]).toEqual([200, first.order_id])
  })
})

describe('a change and an order at once', () => {
  /**
   * Stops whoever writes in `table` just after doing it, with its transaction open, until the
   * function it returns is called.
   */
  const holdAfter = async (event: string, table: string) => {
    await query(`
      create function pg_temp_hold() returns trigger language plpgsql as
        $$ begin perform pg_advisory_xact_lock(1); return null; end $$;
      create trigger hold after ${event} on orders.${table}
        for each row execute function pg_temp_hold()`)
    const blocker = await connect()
    await blocker.query('select pg_advisory_lock(1)')
    return async () => {
      await blocker.end()
    }
  }
  afterEach(() => query('drop function if exists pg_temp_hold() cascade'))

  const waiting = (expected: number) =>
    expect
      .poll(
        async () =>
          (
            await query(`
              select count(*)::int as n from pg_stat_activity
              where datname = current_database() and wait_event_type = 'Lock'`)
          )[0].n,
        { interval: 10, timeout: 2000 },
      )
      .toBe(expected)

  it('refuses the change if the order came first, and nothing else waits', async () => {
    const release = await holdAfter('insert', 'table_sessions')
    try {
      const order = orderWater({ currency: 'EUR' })
      await waiting(1)
      // Any other change of the panel goes ahead.
      expect((await manage('PUT', '/merchant', { name: 'Bar La Gaviota Inventada' })).status).toBe(200)
      const changed = change('USD')
      await waiting(2)
      await release()
      expect((await order).status).toBe(201)
      expect(answer(await changed)).toEqual(OPEN)
      expect(await current()).toBe('EUR')
    } finally {
      await release().catch(() => {})
    }
  })

  it('refuses the order if the change came first', async () => {
    const release = await holdAfter('update of currency', 'merchants')
    try {
      const changed = change('USD')
      await waiting(1)
      const order = orderWater({ currency: 'EUR' })
      const old = orderWater({}, { table: 2 })
      await waiting(3)
      await release()
      expect(answer(await changed)).toEqual([200, { currency: 'USD' }])
      expect(answer(await order)).toEqual(stale(200))
      // Without a currency there is nothing to compare, and its session is in the new one.
      expect([(await old).status, (await old).body.view.session.currency]).toEqual([201, 'USD'])
    } finally {
      await release().catch(() => {})
    }
  })

  it('does not make an order wait for the other changes of the panel', async () => {
    const manager = await connect()
    try {
      await manager.query('begin')
      await manager.query('select id from orders.merchants where id = $1 for no key update', [
        merchantId(1),
      ])
      expect((await orderWater({ currency: 'EUR' })).status).toBe(201)
    } finally {
      await manager.end()
    }
  })

  it('checks a product with the currency there is when it is saved', async () => {
    const release = await holdAfter('update of currency', 'merchants')
    try {
      const changed = change('CLP')
      await waiting(1)
      const id = randomUUID()
      const saved = manage('PUT', `/products/${id}`, await water({ currency: 'EUR' }))
      const old = manage('PUT', `/products/${randomUUID()}`, await water({ price_cents: 150 }))
      await waiting(3)
      await release()
      expect((await changed).status).toBe(200)
      expect(answer(await saved)).toEqual(refusal(409, 'currency_changed'))
      expect(answer(await old)).toEqual(INVALID)
    } finally {
      await release().catch(() => {})
    }
  })
})

/** What is sent to create a product in the first section of the merchant. */
async function water(fields: object = {}) {
  const [section] = await query(
    'select id from orders.menu_sections where merchant_id = $1 order by position limit 1',
    [merchantId(1)],
  )
  return {
    version: null,
    section_id: section.id,
    name: 'Agua',
    description: null,
    category: 'drink',
    station: 'bar',
    price_cents: 200,
    allergens: [],
    option_groups: [],
    ...fields,
  }
}

describe('the prices of a product', () => {
  const options = (max: number, ...prices: number[]) => ({
    id: randomUUID(),
    name: 'Extras',
    min_choices: 0,
    max_choices: max,
    options: prices.map((price_delta_cents) => ({
      id: randomUUID(),
      name: 'Extra',
      price_delta_cents,
      allergens: [],
    })),
  })
  /** A merchant of its own, so that the menu of the seed does not change. */
  const openBar = async (currency: Currency) => {
    const { id, manager } = await newMerchant()
    const section = randomUUID()
    await manager.call('PUT', `/manager/sections/${section}`, { name: 'Bebidas' })
    const set = (currency: Currency) =>
      manager.call('PUT', '/manager/merchant/currency', { currency })
    expect((await set(currency)).status).toBe(200)
    const save = async (fields: object, product: string = randomUUID()) =>
      manager.call('PUT', `/manager/products/${product}`, {
        ...(await water()),
        section_id: section,
        ...fields,
      })
    return { id, manager, set, save }
  }

  it.each<[Currency, number, number]>([
    ['EUR', 100_000, 1],
    ['USD', 100_000, 1],
    ['PEN', 500_000, 1],
    ['MXN', 2_000_000, 1],
    ['ARS', 200_000_000, 1],
    ['CLP', 100_000_000, 100],
    ['COP', 500_000_000, 100],
  ])('in %s can be up to %i', async (currency, max, step) => {
    const { save } = await openBar(currency)
    const status = async (fields: object) => (await save({ currency, ...fields })).status
    expect(await status({ price_cents: max })).toBe(200)
    expect(await status({ option_groups: [options(1, max)] })).toBe(200)
    expect(answer(await save({ price_cents: max + step }))).toEqual(INVALID)
    expect(answer(await save({ option_groups: [options(1, max + step)] }))).toEqual(INVALID)
  })

  it('are whole in the currencies without decimals, and only in them', async () => {
    for (const currency of CURRENCIES) {
      const { save } = await openBar(currency)
      const expected = ['CLP', 'COP'].includes(currency) ? 400 : 200
      expect((await save({ price_cents: 250 })).status, currency).toBe(expected)
      expect((await save({ option_groups: [options(1, 50)] })).status, currency).toBe(expected)
      expect((await save({ price_cents: 300, option_groups: [options(1, 0, 100)] })).status).toBe(200)
    }
  })

  it('fit in an integer with the dearest options that can be chosen together', async () => {
    const { save } = await openBar('ARS')
    const M = 200_000_000
    // The price, nine options and the rest up to 2_147_483_647: exactly the limit.
    const rest = 2_147_483_647 - 10 * M
    const groups = (last: number, max = 5) => [options(max, 0, M, M, M, M, M), options(5, 1, last, M, M, M, M)]
    expect((await save({ price_cents: M, option_groups: groups(rest) })).status).toBe(200)
    expect(answer(await save({ price_cents: M, option_groups: groups(rest + 1) }))).toEqual(INVALID)
    // The same options, if fewer can be chosen.
    expect((await save({ price_cents: M, option_groups: groups(rest + 1, 4) })).status).toBe(200)
  })

  it('are refused if they were typed in another currency', async () => {
    const { save, set } = await openBar('EUR')
    const id = randomUUID()
    const body = { currency: 'EUR', price_cents: 250 }
    expect(answer(await save(body, id))).toEqual([200, { id, version: 1 }])
    await set('CLP')
    // A retry of the creation finds it.
    expect(answer(await save(body, id))).toEqual([200, { id, version: 1 }])
    const edit = (fields: object) => save({ version: 1, ...fields }, id)
    expect(answer(await edit(body))).toEqual(refusal(409, 'currency_changed'))
    expect(answer(await edit({ ...body, currency: 'GBP' }))).toEqual(INVALID)
    // An old app does not send it, but the price has to be valid.
    expect(answer(await edit({ price_cents: 250 }))).toEqual(INVALID)
    expect(answer(await edit({ price_cents: 300 }))).toEqual([200, { id, version: 2 }])
  })

  it('add up exactly in the largest order', async () => {
    await change('ARS')
    await query('update orders.products set price_cents = $2 where id = $1', [productId(4), 2_147_483_647])
    const total = 2_147_483_647 * 20 * 30
    const items = Array.from({ length: 30 }, () => line(4, 20))
    const token = newToken()
    const res = await orderWater({ currency: 'ARS', expected_total_cents: total, items }, { token })
    expect([res.status, res.body.view.total_cents]).toEqual([201, total])
    const { id } = res.body.view.session
    await as('waiter', 'POST', `/sessions/${id}/confirm`)
    await call('POST', '/v1/session/bill', token, { payment_method: 'card' })
    expect((await as('waiter', 'GET', `/sessions/${id}`)).body.total_cents).toBe(total)
    expect((await tasks()).find((task) => task.kind === 'bill').total_cents).toBe(total)
    expect((await manage('GET', '/orders/active')).body.sessions[0].total_cents).toBe(total)
    expect((await manage('GET', '/stats')).body.now.sales_cents).toBe(total)
  })
})
