import { randomUUID } from 'node:crypto'
import { afterEach, describe, expect, it } from 'vitest'
import { answer, ISO, refusal, useStaffApi, UUID } from './staff-support'
import { merchantId, newToken, qr, tableId } from './support'

const { as, call, expectConsistent, newMerchant, query, ready, seat, tasks, tokenOf } =
  useStaffApi()

afterEach(expectConsistent)

const manage = (path: string) =>
  call('GET', `/v1/manager/orders${path}`, tokenOf('manager'), undefined, merchantId(1))
const history = async (search = '') => (await manage(`/history${search}`)).body
const ids = (page: any) => page.sessions.map((session: any) => session.id)
const act = (who: 'waiter' | 'manager', action: string, id: string, items?: string[]) =>
  as(who, 'POST', `/sessions/${id}/${action}`, items && { cancel_item_ids: items })

describe('orders in progress', () => {
  it('has every open table with its items, oldest first', async () => {
    expect(answer(await manage('/active'))).toEqual([200, { server_time: ISO, currency: 'EUR', sessions: [] }])
    const first = await seat([4, 9])
    const pending = await seat([1], { table: 3, confirmed: false })
    await ready(first.itemIds[0]!)
    const [delivery] = (await tasks()).filter((task) => task.kind === 'deliver')
    await as('waiter', 'POST', `/tasks/${delivery.id}/claim`)
    await as('waiter', 'POST', `/tasks/${delivery.id}/complete`)

    const item = (id: string | undefined, name: string, station: string, price: number) => ({
      id,
      order_id: UUID,
      ordered_at: ISO,
      served_at: null,
      name,
      station,
      quantity: 1,
      unit_price_cents: price,
      status: 'pending',
      notes: null,
      options: [],
    })
    const session = {
      created_at: ISO,
      confirmed_at: null,
      confirmed_by_name: null,
      closed_at: null,
      closed_by_name: null,
      rejected: false,
    }
    expect((await manage('/active')).body.sessions).toEqual([
      {
        ...session,
        id: first.sessionId,
        status: 'open',
        table_label: 'Terraza 1',
        confirmed_at: ISO,
        confirmed_by_name: 'Camarera de prueba',
        total_cents: 900,
        items: [
          { ...item(first.itemIds[0], 'Agua mineral 50 cl', 'bar', 200), status: 'served', served_at: ISO },
          item(first.itemIds[1], 'Pimientos de Padrón', 'kitchen', 700),
        ],
      },
      {
        ...session,
        id: pending.sessionId,
        status: 'pending',
        table_label: 'Terraza 3',
        total_cents: 220,
        items: [item(pending.itemIds[0], 'Caña de cerveza', 'bar', 220)],
      },
    ])
    expect(await history()).toEqual({ currency: 'EUR', sessions: [], next_cursor: null })
  })

  it('shows options and notes', async () => {
    const sent = await call('POST', `/v1/t/${qr(1)}/orders`, newToken(), {
      client_request_id: randomUUID(),
      expected_total_cents: 340,
      items: [
        {
          product_id: '40000000-0000-4000-8000-000000000015',
          quantity: 2,
          option_ids: ['60000000-0000-4000-8000-000000000021'],
          notes: 'Muy caliente',
        },
      ],
    })
    expect(sent.status).toBe(201)
    expect((await manage('/active')).body.sessions[0]).toMatchObject({
      total_cents: 340,
      items: [
        {
          quantity: 2,
          unit_price_cents: 170,
          notes: 'Muy caliente',
          options: [{ group_name: 'Tipo', name: 'Con bebida de soja', price_delta_cents: 20 }],
        },
      ],
    })
  })
})

describe('history', () => {
  it('says who confirmed and who closed, once, and what was cancelled', async () => {
    const { sessionId, itemIds } = await seat([4, 9])
    await ready(itemIds[0]!)
    const [delivery] = await tasks()
    await as('waiter', 'POST', `/tasks/${delivery.id}/claim`)
    await as('waiter', 'POST', `/tasks/${delivery.id}/complete`)
    // The second one is a retry by another person.
    for (const who of ['manager', 'waiter'] as const) {
      expect((await act(who, 'close', sessionId, [itemIds[1]!])).status).toBe(200)
    }
    const page = await history()
    expect(page.next_cursor).toBeNull()
    expect(page.sessions).toMatchObject([
      {
        id: sessionId,
        status: 'closed',
        confirmed_at: ISO,
        confirmed_by_name: 'Camarera de prueba',
        closed_at: ISO,
        closed_by_name: 'Encargada de prueba',
        rejected: false,
        total_cents: 200,
        items: [
          { status: 'served', served_at: ISO },
          { status: 'cancelled', served_at: null },
        ],
      },
    ])
    expect((await manage('/active')).body.sessions).toEqual([])
  })

  it('marks the rejected ones, with who rejected them first', async () => {
    const { sessionId } = await seat([4], { confirmed: false })
    for (const who of ['manager', 'waiter'] as const) await act(who, 'reject', sessionId)
    expect((await history()).sessions).toMatchObject([
      {
        id: sessionId,
        rejected: true,
        confirmed_at: null,
        confirmed_by_name: null,
        closed_by_name: 'Encargada de prueba',
        total_cents: 0,
      },
    ])
  })

  it('has no name for what was closed before it was recorded', async () => {
    const { sessionId, itemIds } = await seat([4])
    await act('waiter', 'close', sessionId, itemIds)
    await query('update orders.table_sessions set closed_by = null')
    expect((await history()).sessions[0].closed_by_name).toBeNull()
  })

  /** Closed and empty sessions of the seed's merchant, with these closing times. */
  const addClosed = async (times: string[]): Promise<string[]> => {
    const rows = await query(
      `insert into orders.table_sessions (merchant_id, dining_table_id, status, created_at, closed_at)
       select $1, $2, 'closed', t - interval '1 hour', t from unnest($3::timestamptz[]) t returning id`,
      [merchantId(1), tableId(1), times],
    )
    return rows.map((row) => row.id)
  }

  it('has pages of 30, without gaps or repeats even when the times are equal', async () => {
    // Microseconds apart, or not at all.
    const times = Array.from(
      { length: 65 },
      (_, i) => `2026-12-20 20:00:00.${String(100_000 + Math.floor(i / 10)).padStart(6, '0')}+00`,
    )
    const all = await addClosed(times)
    const pages = [await history()]
    while (pages.at(-1).next_cursor) {
      pages.push(await history(`?cursor=${pages.at(-1).next_cursor}`))
    }
    expect(pages.map((page) => page.sessions.length)).toEqual([30, 30, 5])
    const seen = pages.flatMap(ids)
    expect([...seen].sort()).toEqual([...all].sort())
    expect(ids(await history(`?day=2026-12-20&cursor=${pages[0].next_cursor}`))).toEqual(
      ids(pages[1]),
    )
    // Exactly one page: there is no other.
    await query('delete from orders.table_sessions where id <> all($1)', [seen.slice(0, 30)])
    expect((await history()).next_cursor).toBeNull()
  })

  it('counts days as in Spain, also when the clocks change', async () => {
    const [before, first, last, after] = await addClosed([
      '2026-10-25 00:30:00+02',
      '2026-10-25 23:59:59.999999+01',
      '2026-10-24 23:59:59.999999+02',
      '2026-10-26 00:00:00+01',
    ])
    expect(ids(await history('?day=2026-10-25'))).toEqual([first, before])
    expect(ids(await history('?day=2026-10-24'))).toEqual([last])
    expect(ids(await history('?day=2026-10-26'))).toEqual([after])
    expect(await history('?day=2026-10-27')).toEqual({ currency: 'EUR', sessions: [], next_cursor: null })
  })

  it('rejects a malformed day or cursor', async () => {
    const cursor = (text: string) => Buffer.from(text).toString('base64url')
    for (const search of [
      '?day=',
      '?day=24/12/2026',
      '?day=2026-02-30',
      '?day=0000-01-01',
      '?page=2',
      '?cursor=',
      '?cursor=x',
      `?cursor=${cursor('2026-12-24T10:00:00.000000Z')}`,
      `?cursor=${cursor(`2026-02-30T10:00:00.000000Z|${randomUUID()}`)}`,
      `?cursor=${cursor(`0000-01-01T10:00:00.000000Z|${randomUUID()}`)}`,
      `?cursor=${cursor('2026-12-24T10:00:00.000000Z|x')}`,
    ]) {
      expect(answer(await manage(`/history${search}`)), search).toEqual(refusal(400, 'invalid_request'))
    }
    expect((await manage('/history?day=9999-12-31')).status).toBe(200)
  })

  it('shows a table with its current name, also when it is retired', async () => {
    const bar = await newMerchant()
    const { created } = (await bar.manager.call('POST', '/manager/tables', { labels: ['Vieja'] })).body
    await query(
      `insert into orders.table_sessions (merchant_id, dining_table_id, status, closed_at)
       values ($1, $2, 'closed', now())`,
      [bar.id, created[0].id],
    )
    await bar.manager.call('PUT', `/manager/tables/${created[0].id}`, { label: 'Nueva' })
    await bar.manager.call('POST', `/manager/tables/${created[0].id}/retire`)
    const { sessions } = (await bar.manager.call('GET', '/manager/orders/history')).body
    expect(sessions).toMatchObject([{ table_label: 'Nueva', items: [], total_cents: 0 }])
  })
})
