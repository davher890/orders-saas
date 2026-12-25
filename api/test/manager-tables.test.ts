import { randomUUID } from 'node:crypto'
import { afterEach, describe, expect, it } from 'vitest'
import { answer, refusal, useStaffApi, UUID } from './staff-support'
import { newToken } from './support'

const { call, expectConsistent, newMerchant, race } = useStaffApi()

afterEach(expectConsistent)

type Bar = Awaited<ReturnType<typeof newMerchant>>
const create = async (bar: Bar, ...labels: string[]) =>
  (await bar.manager.call('POST', '/manager/tables', { labels })).body.created as any[]
const list = async (bar: Bar) => (await bar.manager.call('GET', '/manager/tables')).body.tables as any[]
const act = (bar: Bar, id: string, action: string, body?: unknown) =>
  bar.manager.call('POST', `/manager/tables/${id}/${action}`, body)
const rename = (bar: Bar, id: string, label: string) =>
  bar.manager.call('PUT', `/manager/tables/${id}`, { label })
const range = (n: number, name = 'Terraza') => Array.from({ length: n }, (_, i) => `${name} ${i + 1}`)

const IN_USE = refusal(409, 'table_in_use')
const TAKEN = refusal(409, 'label_taken')

/** A merchant with one product, somebody on shift and one table. */
async function openBar() {
  const bar = await newMerchant()
  const waiter = await bar.hire('waiter', { onShift: true })
  const [section, product] = [randomUUID(), randomUUID()]
  await bar.manager.call('PUT', `/manager/sections/${section}`, { name: 'Bebidas' })
  const saved = await bar.manager.call('PUT', `/manager/products/${product}`, {
    version: null,
    section_id: section,
    name: 'Agua',
    description: null,
    category: 'drink',
    station: 'bar',
    price_cents: 100,
    allergens: [],
    option_groups: [],
  })
  expect(saved.status).toBe(200)
  const [table] = await create(bar, 'Terraza 1')
  const order = (qrToken: string, token = newToken()) =>
    call('POST', `/v1/t/${qrToken}/orders`, token, {
      client_request_id: randomUUID(),
      expected_total_cents: 100,
      items: [{ product_id: product, quantity: 1 }],
    })
  return { ...bar, waiter, table, order }
}

describe('creating tables', () => {
  it('creates those that are missing, so it can be repeated', async () => {
    const bar = await newMerchant()
    const labels = ['Terraza 10', ' Terraza 2 ', 'Barra', 'Terraza 2']
    const table = (label: string) => ({
      id: UUID,
      label,
      qr_token: UUID,
      is_active: true,
      session_status: null,
    })
    expect(answer(await bar.manager.call('POST', '/manager/tables', { labels }))).toEqual([
      200,
      { created: ['Terraza 10', 'Terraza 2', 'Barra'].map(table), existing: [] },
    ])
    const again = await bar.manager.call('POST', '/manager/tables', { labels: [...labels, 'Nueva'] })
    expect(answer(again)).toEqual([
      200,
      { created: [table('Nueva')], existing: ['Terraza 10', 'Terraza 2', 'Barra'] },
    ])
    expect(await list(bar)).toEqual(['Barra', 'Nueva', 'Terraza 2', 'Terraza 10'].map(table))
  })

  it('creates none twice when two managers do it at once', async () => {
    const bar = await newMerchant()
    const other = await bar.hire('manager')
    const labels = range(20)
    const [first, second] = await race(
      { table: 'merchants', id: bar.id },
      () => bar.manager.call('POST', '/manager/tables', { labels }),
      () => other.call('POST', '/manager/tables', { labels }),
    )
    expect([first.body.created.length, second.body.created.length]).toEqual([20, 0])
    expect(second.body.existing).toEqual(labels)
  })

  it('admits 200 active tables, not counting the retired ones', async () => {
    const bar = await newMerchant()
    const [first] = await create(bar, ...range(100))
    await create(bar, ...range(99, 'Sala'))
    const add = (...labels: string[]) => bar.manager.call('POST', '/manager/tables', { labels })
    const FULL = refusal(409, 'too_many_tables')
    expect(answer(await add('Una', 'Dos'))).toEqual(FULL)
    // One is new and the other exists.
    expect((await add('Una', 'Terraza 1')).body.created).toHaveLength(1)
    expect((await add('Terraza 1')).status).toBe(200)

    await act(bar, first.id, 'retire')
    expect((await add('Otra')).status).toBe(200)
    expect(answer(await act(bar, first.id, 'restore'))).toEqual(FULL)
    // Restoring one that is active changes nothing, so the limit does not matter.
    const active = (await list(bar)).find((table) => table.is_active)
    expect((await act(bar, active.id, 'restore')).status).toBe(200)
  })

  it('rejects malformed data', async () => {
    const bar = await newMerchant()
    for (const labels of [undefined, [], [''], [' '], ['a'.repeat(41)], [1], 'x', range(101)]) {
      const res = await bar.manager.call('POST', '/manager/tables', { labels })
      expect(answer(res)).toEqual(refusal(400, 'invalid_request'))
    }
    const [table] = await create(bar, '🍺'.repeat(40))
    for (const [path, body] of [
      [`/${table.id}`, { label: '' }],
      [`/${table.id}`, { label: 'x', is_active: false }],
      ['/x', { label: 'x' }],
    ] as const) {
      expect((await bar.manager.call('PUT', `/manager/tables${path}`, body)).status).toBe(400)
    }
    for (const body of [undefined, {}, { current_qr_token: 'x' }]) {
      expect((await act(bar, table.id, 'renew-qr', body)).status).toBe(400)
    }
  })
})

describe('a table', () => {
  it('can be renamed, also while in use, but not like another active one', async () => {
    const bar = await openBar()
    await create(bar, 'Barra')
    await bar.order(bar.table.qr_token)
    expect(answer(await rename(bar, bar.table.id, 'Barra'))).toEqual(TAKEN)
    const renamed = { ...bar.table, label: 'Patio', session_status: 'pending' }
    for (let i = 0; i < 2; i++) {
      expect(answer(await rename(bar, bar.table.id, ' Patio '))).toEqual([200, renamed])
    }
    expect((await bar.waiter.call('GET', '/staff/tasks')).body.tasks[0].table_label).toBe('Patio')
  })

  it('keeps its QR when it is retired and restored', async () => {
    const bar = await openBar()
    const { id, qr_token } = bar.table
    for (let i = 0; i < 2; i++) {
      expect(answer(await act(bar, id, 'retire'))).toEqual([200, { ...bar.table, is_active: false }])
    }
    expect((await call('GET', `/v1/t/${qr_token}/menu`)).status).toBe(404)
    expect((await bar.waiter.call('GET', '/staff/tables')).body.tables).toEqual([])
    expect(await list(bar)).toHaveLength(1)
    for (let i = 0; i < 2; i++) {
      expect(answer(await act(bar, id, 'restore'))).toEqual([200, bar.table])
    }
    expect((await bar.order(qr_token)).status).toBe(201)
  })

  it('gives up its name when it is retired', async () => {
    const bar = await newMerchant()
    const [old] = await create(bar, 'Barra')
    await act(bar, old.id, 'retire')
    const [replacement] = await create(bar, 'Barra')
    expect(replacement.id).not.toBe(old.id)
    expect((await list(bar)).map((table) => table.id)).toEqual([replacement.id, old.id])
    expect(answer(await act(bar, old.id, 'restore'))).toEqual(TAKEN)
    expect((await rename(bar, old.id, 'Barra vieja')).body.is_active).toBe(false)
    expect((await act(bar, old.id, 'restore')).body.is_active).toBe(true)
  })

  it('cannot be retired until its session is closed', async () => {
    const bar = await openBar()
    const ordered = await bar.order(bar.table.qr_token)
    const { session, items } = ordered.body.view
    expect(answer(await act(bar, bar.table.id, 'retire'))).toEqual(IN_USE)
    await bar.waiter.call('POST', `/staff/sessions/${session.id}/confirm`)
    expect((await list(bar))[0].session_status).toBe('open')
    expect(answer(await act(bar, bar.table.id, 'retire'))).toEqual(IN_USE)
    await bar.waiter.call('POST', `/staff/sessions/${session.id}/close`, {
      cancel_item_ids: items.map((item: any) => item.id),
    })
    expect((await act(bar, bar.table.id, 'retire')).body).toMatchObject({
      is_active: false,
      session_status: null,
    })
  })

  it.each([true, false])('is never retired with an order in it (order first: %s)', async (orderFirst) => {
    const bar = await openBar()
    const retire = () => act(bar, bar.table.id, 'retire')
    const order = () => bar.order(bar.table.qr_token)
    const lock = { table: 'dining_tables', id: bar.table.id }
    if (orderFirst) {
      const [ordered, retired] = await race(lock, order, retire)
      expect([ordered.status, answer(retired)]).toEqual([201, IN_USE])
    } else {
      const [retired, ordered] = await race(lock, retire, order)
      expect([retired.status, answer(ordered)]).toEqual([200, refusal(404, 'table_not_found')])
    }
  })
})

describe('renewing a QR', () => {
  const renew = (bar: Bar, table: any) =>
    act(bar, table.id, 'renew-qr', { current_qr_token: table.qr_token })

  it('replaces it once, however often the request is repeated', async () => {
    const bar = await openBar()
    const first = await renew(bar, bar.table)
    expect(answer(first)).toEqual([200, { ...bar.table, qr_token: UUID }])
    expect(first.body.qr_token).not.toBe(bar.table.qr_token)
    expect(answer(await renew(bar, bar.table))).toEqual(answer(first))
    expect((await call('GET', `/v1/t/${bar.table.qr_token}/menu`)).status).toBe(404)
    expect((await call('GET', `/v1/t/${first.body.qr_token}/menu`)).status).toBe(200)
  })

  it('lets seated customers see their order, and order again only with the new one', async () => {
    const bar = await openBar()
    const customer = newToken()
    const before = await bar.order(bar.table.qr_token, customer)
    const { qr_token } = (await renew(bar, bar.table)).body
    expect((await call('GET', '/v1/session', customer)).body).toEqual(before.body.view)
    expect((await bar.order(bar.table.qr_token, customer)).status).toBe(404)
    const after = await bar.order(qr_token, customer)
    expect([after.status, after.body.view.session.id]).toEqual([201, before.body.view.session.id])
  })

  it.each([true, false])('saves an order in flight or refuses it (order first: %s)', async (orderFirst) => {
    const bar = await openBar()
    const lock = { table: 'dining_tables', id: bar.table.id }
    const order = () => bar.order(bar.table.qr_token)
    const change = () => renew(bar, bar.table)
    const statuses = orderFirst
      ? (await race(lock, order, change)).map((res) => res.status)
      : (await race(lock, change, order)).map((res) => res.status)
    expect(statuses).toEqual(orderFirst ? [201, 200] : [200, 404])
  })
})
