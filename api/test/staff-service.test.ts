import { randomUUID } from 'node:crypto'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { answer, ISO, staffId, useStaffApi } from './staff-support'
import { line, merchantId, newToken, orderBody, qr, tableId } from './support'

const {
  as,
  call,
  connect,
  expectConsistent,
  onShift,
  order,
  query,
  ready,
  seat,
  statuses,
  tasks,
} = useStaffApi()

afterEach(expectConsistent)

describe('shift', () => {
  const shift = (who: Parameters<typeof as>[0], on: unknown) =>
    as(who, 'PUT', '/shift', { on_shift: on })

  it('starts once and ends once', async () => {
    const first = await shift('manager', true)
    expect(answer(first)).toEqual([200, { on_shift_since: ISO, released_tasks: 0 }])
    expect((await shift('manager', true)).body).toEqual(first.body)
    expect((await as('manager', 'GET', '/me')).body.on_shift_since).toBe(first.body.on_shift_since)

    const ended = [200, { on_shift_since: null, released_tasks: 0 }]
    expect(answer(await shift('manager', false))).toEqual(ended)
    expect(answer(await shift('manager', false))).toEqual(ended)
    expect((await as('manager', 'GET', '/me')).body.on_shift_since).toBeNull()
  })

  it('frees the tasks of whoever leaves, merging deliveries of one table and station', async () => {
    const { itemIds } = await seat([4, 4])
    await seat([1], { table: 2, confirmed: false })
    for (const item of itemIds) {
      await ready(item)
      const [open] = (await tasks()).filter((t) => t.kind === 'deliver' && t.status === 'open')
      await as('waiter', 'POST', `/tasks/${open.id}/claim`)
    }
    const confirmation = (await tasks()).find((t) => t.kind === 'confirm_session')
    await as('waiter', 'POST', `/tasks/${confirmation.id}/claim`)

    expect((await shift('waiter', false)).body.released_tasks).toBe(3)
    expect((await tasks()).map((t) => [t.kind, t.status, t.items.length]).sort()).toEqual([
      ['confirm_session', 'open', 1],
      ['deliver', 'open', 2],
    ])
    expect((await shift('waiter', false)).body.released_tasks).toBe(0)
  })

  it('leaves the tasks of others alone, even those of a manager who leaves', async () => {
    await seat([4], { confirmed: false })
    await onShift('manager')
    const [task] = await tasks()
    await as('waiter', 'POST', `/tasks/${task.id}/claim`)
    expect((await shift('manager', false)).body.released_tasks).toBe(0)
    expect((await tasks())[0].claimed_by.id).toBe(staffId('waiter'))
  })

  it('rejects malformed data', async () => {
    for (const body of [undefined, '{', {}, { on_shift: 'true' }, { on_shift: true, role: 'x' }]) {
      const res = await as('waiter', 'PUT', '/shift', body)
      expect(answer(res)).toEqual([400, { error: 'invalid_request' }])
    }
  })
})

describe('pausing the orders', () => {
  const pause = (who: Parameters<typeof as>[0], minutes: unknown) =>
    as(who, 'PUT', '/orders-pause', { minutes })
  const menu = async (table = 1) => (await call('GET', `/v1/t/${qr(table)}/menu`)).body
  const REFUSED = [423, { error: 'not_accepting_orders' }]

  it('stops new orders, and only those, until somebody starts them again', async () => {
    const { customer, itemIds } = await seat([4])
    const paused = await pause('station', 20)
    expect(answer(paused)).toEqual([200, { orders_paused_until: ISO }])
    const until = paused.body.orders_paused_until
    expect(Math.abs(Date.parse(until) - Date.now() - 20 * 60_000)).toBeLessThan(5000)

    expect(await menu()).toMatchObject({ accepting_orders: false, orders_paused_until: until })
    expect(answer(await order(customer, [4]))).toEqual(REFUSED)
    expect(answer(await order(newToken(), [4], 2))).toEqual(REFUSED)
    // Everybody at work sees it, and what was ordered goes on.
    for (const path of ['/tasks', '/stations/bar/items']) {
      expect((await as('manager', 'GET', path)).body.orders_paused_until).toBe(until)
    }
    await ready(itemIds[0]!)
    expect(await tasks()).toHaveLength(1)

    expect(answer(await pause('waiter', 0))).toEqual([200, { orders_paused_until: null }])
    expect(await menu()).toMatchObject({ accepting_orders: true, orders_paused_until: null })
    expect((await order(customer, [4])).status).toBe(201)
  })

  it('ends by itself', async () => {
    await pause('manager', 10)
    await query(`update orders.merchants set orders_paused_until = now() - interval '1 second'`)
    expect(await menu()).toMatchObject({ accepting_orders: true, orders_paused_until: null })
    expect((await as('waiter', 'GET', '/tasks')).body.orders_paused_until).toBeNull()
    expect((await order(newToken(), [4])).status).toBe(201)
  })

  it('still answers a phone that repeats an order made before', async () => {
    const token = newToken()
    const body = orderBody(200, line(4))
    const send = () => call('POST', `/v1/t/${qr(1)}/orders`, token, body)
    const first = await send()
    await pause('waiter', 10)
    const again = await send()
    expect(again.status).toBeLessThan(300)
    expect(again.body.order_id).toBe(first.body.order_id)
  })

  it('is only for its own merchant', async () => {
    await onShift('otherWaiter')
    await pause('waiter', 10)
    expect((await menu(4)).accepting_orders).toBe(true)
  })

  it('rejects malformed data', async () => {
    for (const minutes of [undefined, null, '10', -1, 1.5, 121]) {
      expect(answer(await pause('waiter', minutes))).toEqual([400, { error: 'invalid_request' }])
    }
  })
})

describe('tasks', () => {
  const act = (who: Parameters<typeof as>[0], action: string, id: string) =>
    as(who, 'POST', `/tasks/${id}/${action}`)

  it('lists what must be confirmed and delivered, oldest first', async () => {
    const pending = await seat([9, 4], { confirmed: false })
    const { sessionId, itemIds } = await seat([1, 9], { table: 2 })
    await ready(itemIds[0]!)
    const res = await as('manager', 'GET', '/tasks')
    const item = (id: string | undefined, name: string) => ({
      id,
      name,
      quantity: 1,
      options: [],
      notes: null,
      first_order_of_new_phone: false,
    })

    expect(answer(res)).toEqual([
      200,
      {
        server_time: ISO,
        currency: 'EUR',
        orders_paused_until: null,
        tasks: [
          {
            id: expect.any(String),
            kind: 'confirm_session',
            station: null,
            status: 'open',
            session_id: pending.sessionId,
            table_label: 'Terraza 1',
            created_at: ISO,
            claimed_by: null,
            payment_method: null,
            total_cents: null,
            items: [
              item(pending.itemIds[0], 'Pimientos de Padrón'),
              item(pending.itemIds[1], 'Agua mineral 50 cl'),
            ],
          },
          {
            id: expect.any(String),
            kind: 'deliver',
            station: 'bar',
            status: 'open',
            session_id: sessionId,
            table_label: 'Terraza 2',
            created_at: ISO,
            claimed_by: null,
            payment_method: null,
            total_cents: null,
            items: [
              item(itemIds[0], 'Caña de cerveza'),
            ],
          },
        ],
      },
    ])
    expect(res.body.server_time >= res.body.tasks[1].created_at).toBe(true)
  })

  it('has the time even when there is nothing to do', async () => {
    const res = await as('waiter', 'GET', '/tasks')
    expect(res.body).toEqual({ server_time: ISO, currency: 'EUR', orders_paused_until: null, tasks: [] })
    expect(Math.abs(Date.parse(res.body.server_time) - Date.now())).toBeLessThan(5000)
  })

  it('shows the options and notes', async () => {
    const res = await call('POST', `/v1/t/a0000000-0000-4000-8000-000000000001/orders`, newToken(), {
      client_request_id: randomUUID(),
      expected_total_cents: 2 * 730,
      items: [
        {
          product_id: '40000000-0000-4000-8000-000000000010',
          quantity: 2,
          option_ids: ['60000000-0000-4000-8000-000000000011', '60000000-0000-4000-8000-000000000010'],
          notes: 'Sin sal',
        },
      ],
    })
    expect(res.status).toBe(201)
    expect((await tasks())[0].items).toEqual([
      {
        id: res.body.view.items[0].id,
        name: 'Bocadillo de tortilla',
        quantity: 2,
        options: ['Pimiento frito', 'Queso'],
        notes: 'Sin sal',
        first_order_of_new_phone: false,
      },
    ])
  })

  it('flags the first order of a phone that joined after the confirmation, also when claimed', async () => {
    const { sessionId, itemIds, customer } = await seat([4], { confirmed: false })
    const early = newToken()
    const late = newToken()
    const send = async (token: string): Promise<string> =>
      (await order(token, [4])).body.view.items.at(-1).id
    const flags = (task: any) =>
      Object.fromEntries(task.items.map((i: any) => [i.id, i.first_order_of_new_phone]))

    // Before the confirmation nobody is new, not even the second phone.
    const beforeIds = [itemIds[0]!, await send(early)]
    expect(flags((await tasks())[0])).toEqual({ [beforeIds[0]!]: false, [beforeIds[1]!]: false })
    await as('waiter', 'POST', `/sessions/${sessionId}/confirm`)

    const again = await send(customer)
    const first = await send(late)
    const second = await send(late)
    await ready(...beforeIds, again, first, second)
    const expected = {
      [beforeIds[0]!]: false,
      [beforeIds[1]!]: false,
      [again]: false,
      [first]: true,
      [second]: false,
    }
    const [delivery] = await tasks()
    expect(flags(delivery)).toEqual(expected)
    for (let i = 0; i < 2; i++) {
      const claimed = await act('waiter', 'claim', delivery.id)
      expect([claimed.status, flags(claimed.body)]).toEqual([200, expected])
    }
    const detail = await as('waiter', 'GET', `/sessions/${sessionId}`)
    expect(flags(detail.body)).toEqual(expected)
  })

  it('does not flag a phone that joined before the confirmation and orders later', async () => {
    const { sessionId } = await seat([4], { confirmed: false })
    const early = newToken()
    await call('POST', '/v1/t/a0000000-0000-4000-8000-000000000001/join', early)
    await as('waiter', 'POST', `/sessions/${sessionId}/confirm`)
    await ready((await order(early, [4])).body.view.items.at(-1).id)
    expect((await tasks())[0].items).toEqual([
      expect.objectContaining({ first_order_of_new_phone: false }),
    ])
  })

  it('gives a task to one person, and tells the others who has it', async () => {
    const { itemIds } = await seat([4], { confirmed: false })
    await onShift('waiter2')
    const [task] = await tasks()
    const mine = { id: staffId('waiter'), name: 'Camarera de prueba', me: true }
    const claimed = { ...task, status: 'claimed', claimed_by: mine, currency: 'EUR' }
    expect(task.items.map((item: any) => item.id)).toEqual(itemIds)
    expect(answer(await act('waiter', 'claim', task.id))).toEqual([200, claimed])
    expect(answer(await act('waiter', 'claim', task.id))).toEqual([200, claimed])
    expect(answer(await act('waiter2', 'claim', task.id))).toEqual([
      409,
      { error: 'already_claimed', claimed_by: { id: mine.id, name: mine.name } },
    ])
    const [seen] = (await as('waiter2', 'GET', '/tasks')).body.tasks
    expect(seen.claimed_by).toEqual({ ...mine, me: false })
  })

  it('needs a shift only for claiming', async () => {
    await seat([4], { confirmed: false })
    const [task] = await tasks()
    expect((await as('manager', 'GET', '/tasks')).body.tasks).toHaveLength(1)
    const refused = [409, { error: 'not_on_shift' }]
    expect(answer(await act('manager', 'claim', task.id))).toEqual(refused)
    expect(answer(await act('manager', 'claim', randomUUID()))).toEqual(refused)
    await act('waiter', 'claim', task.id)
    expect(answer(await act('manager', 'release', task.id))).toEqual([200, { task_id: task.id }])
  })

  it('completes a delivery once', async () => {
    const { itemIds } = await seat([4, 4])
    await ready(itemIds[0]!)
    const [task] = await tasks()
    expect(answer(await act('waiter', 'complete', task.id))).toEqual([409, { error: 'not_claimed' }])
    await act('waiter', 'claim', task.id)
    // It goes to another delivery, because this one has been claimed.
    await ready(itemIds[1]!)
    for (let i = 0; i < 2; i++) {
      expect(answer(await act('waiter', 'complete', task.id))).toEqual([200, { task_id: task.id }])
      expect(await statuses()).toEqual(['served', 'ready'])
    }
    for (const action of ['claim', 'release']) {
      expect(answer(await act('waiter', action, task.id))).toEqual([409, { error: 'task_finished' }])
    }
    expect(await tasks()).toHaveLength(1)
  })

  it('lets only a manager release or complete what somebody else claimed', async () => {
    const { itemIds } = await seat([4])
    await ready(...itemIds)
    await onShift('waiter2')
    const [task] = await tasks()
    await act('waiter', 'claim', task.id)
    for (const action of ['release', 'complete']) {
      const res = await act('waiter2', action, task.id)
      expect(answer(res)).toEqual([409, { error: 'claimed_by_other' }])
    }
    expect((await act('manager', 'release', task.id)).status).toBe(200)
    await act('waiter', 'claim', task.id)
    expect((await act('manager', 'complete', task.id)).status).toBe(200)
    expect(await statuses()).toEqual(['served'])
  })

  it('does not complete a confirmation or a cancelled delivery', async () => {
    const { sessionId, itemIds } = await seat([4], { confirmed: false })
    const [confirmation] = await tasks()
    await act('waiter', 'claim', confirmation.id)
    const wrong = await act('waiter', 'complete', confirmation.id)
    expect(answer(wrong)).toEqual([409, { error: 'wrong_kind' }])

    await as('waiter', 'POST', `/sessions/${sessionId}/confirm`)
    await ready(...itemIds)
    const [delivery] = await tasks()
    await act('waiter', 'claim', delivery.id)
    await as('waiter', 'POST', `/sessions/${sessionId}/close`, { cancel_item_ids: itemIds })
    for (const action of ['complete', 'claim']) {
      const res = await act('waiter', action, delivery.id)
      expect(answer(res)).toEqual([409, { error: 'task_finished' }])
    }
    expect(answer(await act('waiter', 'release', delivery.id))).toEqual([200, { task_id: delivery.id }])
  })

  it('merges a released delivery into the open one, and a retry says the same', async () => {
    const { itemIds } = await seat([4, 4])
    await ready(itemIds[0]!)
    const [first] = await tasks()
    await act('waiter', 'claim', first.id)
    expect((await act('waiter', 'release', first.id)).body).toEqual({ task_id: first.id })
    expect((await act('waiter', 'release', first.id)).body).toEqual({ task_id: first.id })

    await act('waiter', 'claim', first.id)
    await ready(itemIds[1]!)
    const second = (await tasks()).find((task) => task.status === 'open')
    expect(second.items).toHaveLength(1)
    for (let i = 0; i < 2; i++) {
      expect((await act('waiter', 'release', first.id)).body).toEqual({ task_id: second.id })
    }
    expect(await tasks()).toEqual([
      expect.objectContaining({ id: second.id, status: 'open', created_at: first.created_at }),
    ])
    expect((await tasks())[0].items.map((item: any) => item.id)).toEqual(itemIds)
  })

  it('rejects an id that is not a UUID', async () => {
    for (const action of ['claim', 'release', 'complete']) {
      expect((await act('waiter', action, "' or 1=1")).status).toBe(400)
    }
  })
})

describe('tables', () => {
  const act = (action: string, id: string, body?: unknown, who: Parameters<typeof as>[0] = 'waiter') =>
    as(who, 'POST', `/sessions/${id}/${action}`, body)
  const tables = async () => (await as('waiter', 'GET', '/tables')).body.tables as any[]
  const detail = async (id: string) => as('waiter', 'GET', `/sessions/${id}`)

  it('lists every table in natural order with its totals', async () => {
    await query(
      `insert into orders.dining_tables (merchant_id, label, is_active)
       values ($1, 'Terraza 10', true), ($1, 'Barra', true), ($1, 'Vieja', false)`,
      [merchantId(1)],
    )
    try {
      const { sessionId, itemIds, customer } = await seat([4, 1, 9], { table: 2 })
      await order(customer, [4, 4], 2)
      await as('station', 'POST', '/items/start', { item_ids: [itemIds[2]] })
      await ready(itemIds[0]!, itemIds[1]!)
      const [delivery] = await tasks()
      await as('waiter', 'POST', `/tasks/${delivery.id}/claim`)
      await as('waiter', 'POST', `/tasks/${delivery.id}/complete`)
      await query(
        `update orders.order_items set status = 'cancelled', cancelled_by = 'staff'
         where id = (select max(id::text)::uuid from orders.order_items where status = 'pending')`,
      )

      const res = await as('waiter', 'GET', '/tables')
      expect(res.body.server_time).toEqual(ISO)
      expect(res.body.tables.map((table: any) => table.label)).toEqual([
        'Barra',
        'Terraza 1',
        'Terraza 2',
        'Terraza 3',
        'Terraza 10',
      ])
      expect(res.body.tables[1]).toEqual({ id: tableId(1), label: 'Terraza 1', session: null })
      expect(res.body.tables[2].session).toEqual({
        id: sessionId,
        status: 'open',
        payment_method: null,
        created_at: ISO,
        opened_at: ISO,
        last_order_at: ISO,
        counts: { pending: 1, preparing: 1, ready: 0, served: 2 },
        total_cents: 200 + 220 + 700 + 200,
        has_new_phone_order: false,
        waiting_tasks: 0,
      })
    } finally {
      await query(`delete from orders.dining_tables where label in ('Terraza 10', 'Barra', 'Vieja')`)
    }
  })

  it('keeps showing a deactivated table while somebody is sitting at it', async () => {
    const { sessionId } = await seat([4], { confirmed: false })
    await query('update orders.dining_tables set is_active = false where id = any($1)', [
      [tableId(1), tableId(2)],
    ])
    const shown = await tables()
    expect(shown.map((table) => table.label)).toEqual(['Terraza 1', 'Terraza 3'])
    expect(shown[0].session).toMatchObject({
      id: sessionId,
      status: 'pending',
      opened_at: null,
      waiting_tasks: 1,
    })
  })

  it('shows a session with the items of every phone', async () => {
    const { sessionId, itemIds } = await seat([4, 9])
    const res = await detail(sessionId)
    expect(answer(res)).toEqual([
      200,
      {
        server_time: ISO,
        currency: 'EUR',
        session: {
          id: sessionId,
          status: 'open',
          payment_method: null,
          table_label: 'Terraza 1',
          created_at: ISO,
          opened_at: ISO,
          closed_at: null,
        },
        items: [
          ['Agua mineral 50 cl', 'drink', 'bar', 200],
          ['Pimientos de Padrón', 'food', 'kitchen', 700],
        ].map(([name, category, station, unit_price_cents], i) => ({
          id: itemIds[i],
          order_id: expect.any(String),
          ordered_at: ISO,
          name,
          category,
          station,
          quantity: 1,
          unit_price_cents,
          status: 'pending',
          notes: null,
          options: [],
          first_order_of_new_phone: false,
        })),
        total_cents: 900,
      },
    ])
  })

  it('flags the first order of a phone that joined after the confirmation', async () => {
    const { sessionId, customer } = await seat([4], { confirmed: false })
    const early = newToken()
    await call('POST', '/v1/t/a0000000-0000-4000-8000-000000000001/join', early)
    await act('confirm', sessionId)
    const flags = async () => ({
      items: (await detail(sessionId)).body.items.map((i: any) => i.first_order_of_new_phone),
      table: (await tables())[0].session.has_new_phone_order,
    })
    await order(customer, [4])
    await order(early, [4])
    expect(await flags()).toEqual({ items: [false, false, false], table: false })

    const late = newToken()
    const flagged = (await order(late, [4])).body.view.items.at(-1).id
    await order(late, [4])
    expect(await flags()).toEqual({ items: [false, false, false, true, false], table: true })

    // The warning on the table goes away once that order has been served.
    await ready(flagged)
    const [delivery] = await tasks()
    await as('waiter', 'POST', `/tasks/${delivery.id}/claim`)
    await as('waiter', 'POST', `/tasks/${delivery.id}/complete`)
    expect(await flags()).toEqual({ items: [false, false, false, true, false], table: false })
  })

  it('confirms a table once, whoever had claimed the alert', async () => {
    const { sessionId } = await seat([4], { confirmed: false })
    await onShift('waiter2')
    const [task] = await tasks()
    await as('waiter2', 'POST', `/tasks/${task.id}/claim`)
    const confirmed = [200, { status: 'open' }]
    expect(answer(await act('confirm', sessionId))).toEqual(confirmed)
    const openedAt = (await detail(sessionId)).body.session.opened_at
    expect(answer(await act('confirm', sessionId, undefined, 'waiter2'))).toEqual(confirmed)
    expect((await detail(sessionId)).body.session.opened_at).toBe(openedAt)
    expect(await query('select status, claimed_by from orders.service_tasks')).toEqual([
      { status: 'done', claimed_by: staffId('waiter') },
    ])
    expect(answer(await act('reject', sessionId))).toEqual([409, { error: 'not_pending' }])
  })

  it('rejects a table once and cancels everything', async () => {
    const { sessionId, customer } = await seat([4, 9], { confirmed: false })
    for (let i = 0; i < 2; i++) {
      expect(answer(await act('reject', sessionId))).toEqual([200, { status: 'closed' }])
    }
    const { body } = await detail(sessionId)
    expect(body.session).toMatchObject({ status: 'closed', opened_at: null, closed_at: ISO })
    expect([body.items.map((i: any) => i.status), body.total_cents]).toEqual([
      ['cancelled', 'cancelled'],
      0,
    ])
    expect(answer(await act('confirm', sessionId))).toEqual([409, { error: 'session_closed' }])
    expect(answer(await act('close', sessionId))).toEqual([200, { status: 'closed' }])
    expect((await call('GET', '/v1/session', customer)).status).toBe(410)
    expect((await tables())[0].session).toBeNull()
  })

  it('closes only when the waiter has seen everything that is cancelled', async () => {
    const { sessionId, itemIds, customer } = await seat([4, 9])
    const unserved = (status = 'pending') => [
      { id: itemIds[0], name: 'Agua mineral 50 cl', quantity: 1, status },
      { id: itemIds[1], name: 'Pimientos de Padrón', quantity: 1, status: 'pending' },
    ]
    for (const body of [undefined, {}, { cancel_item_ids: [itemIds[0]] }]) {
      const res = await act('close', sessionId, body)
      expect(answer(res)).toEqual([409, { error: 'unserved_items', items: unserved() }])
    }
    await ready(itemIds[0]!)
    // An order that arrives while the waiter decides.
    const late = (await order(customer, [1])).body.view.items.at(-1).id
    const res = await act('close', sessionId, { cancel_item_ids: itemIds })
    expect(answer(res)).toEqual([
      409,
      {
        error: 'unserved_items',
        items: [
          ...unserved('ready'),
          { id: late, name: 'Caña de cerveza', quantity: 1, status: 'pending' },
        ],
      },
    ])
    expect(await statuses()).toEqual(['ready', 'pending', 'pending'])
    for (let i = 0; i < 2; i++) {
      const closed = await act('close', sessionId, { cancel_item_ids: [...itemIds, late] })
      expect(answer(closed)).toEqual([200, { status: 'closed' }])
    }
    expect(await statuses()).toEqual(['cancelled', 'cancelled', 'cancelled'])
    expect(await tasks()).toEqual([])
    expect(answer(await act('reject', sessionId))).toEqual([409, { error: 'not_pending' }])
  })

  it('closes in one request with everything listed, leaving alone what was served meanwhile', async () => {
    const { sessionId, itemIds } = await seat([4, 1, 9])
    await ready(itemIds[0]!)
    const [delivery] = await tasks()
    await as('waiter', 'POST', `/tasks/${delivery.id}/claim`)
    // The waiter has the three items on the screen, and the first is served before closing.
    await as('waiter', 'POST', `/tasks/${delivery.id}/complete`)
    const res = await act('close', sessionId, { cancel_item_ids: itemIds })
    expect(answer(res)).toEqual([200, { status: 'closed' }])
    expect(await statuses()).toEqual(['served', 'cancelled', 'cancelled'])
    expect((await detail(sessionId)).body.total_cents).toBe(200)
  })

  it('does not close a table that nobody has confirmed', async () => {
    const { sessionId, itemIds } = await seat([4], { confirmed: false })
    const res = await act('close', sessionId, { cancel_item_ids: itemIds })
    expect(answer(res)).toEqual([409, { error: 'not_confirmed' }])
  })

  it('rejects malformed data', async () => {
    const { sessionId } = await seat([4])
    for (const body of ['{', 'null', { cancel_item_ids: ['x'] }, { cancel_item_ids: null }, { force: true }]) {
      expect((await act('close', sessionId, body)).status).toBe(400)
    }
    expect((await detail('x')).status).toBe(400)
  })

  it('returns 503 while something else holds the table, and the retry works', async () => {
    const log = vi.spyOn(console, 'error').mockImplementation(() => {})
    const { sessionId } = await seat([4], { confirmed: false })
    const blocker = await connect()
    try {
      await blocker.query('begin')
      await blocker.query('select 1 from orders.table_sessions for update')
      expect(answer(await act('confirm', sessionId))).toEqual([503, { error: 'try_again' }])
    } finally {
      await blocker.end()
      log.mockRestore()
    }
    expect((await act('confirm', sessionId)).status).toBe(200)
  })
})

describe('cancelling an item', () => {
  const cancel = (id: unknown, remaining: unknown = 0) =>
    as('waiter', 'POST', '/items/cancel', { item_id: id, remaining })
  const detail = async (id: string) => (await as('waiter', 'GET', `/sessions/${id}`)).body
  const setQuantity = (id: string, quantity: number) =>
    query('update orders.order_items set quantity = $2 where id = $1', [id, quantity])

  it('takes it off the total, also for the customer, and can be repeated', async () => {
    const { sessionId, itemIds, customer } = await seat([4, 9])
    for (let i = 0; i < 2; i++) {
      expect(answer(await cancel(itemIds[1]))).toEqual([200, { id: itemIds[1], remaining: 0 }])
    }
    expect(await statuses()).toEqual(['pending', 'cancelled'])
    expect((await detail(sessionId)).total_cents).toBe(200)
    const view = (await call('GET', '/v1/session', customer)).body
    expect(view.total_cents).toBe(200)
    expect(view.items.map((item: any) => item.status)).toEqual(['pending', 'cancelled'])
    expect((await as('station', 'GET', '/stations/kitchen/items')).body.items).toEqual([])
  })

  it('takes off some units and keeps them as cancelled, with their options', async () => {
    const { sessionId, itemIds } = await seat([4])
    await setQuantity(itemIds[0]!, 3)
    await query(
      `insert into orders.order_item_options (merchant_id, order_item_id, group_name, name, price_delta_cents)
       select merchant_id, id, 'Extras', 'Limón', 0 from orders.order_items where id = $1`,
      [itemIds[0]],
    )
    await ready(itemIds[0]!)
    for (let i = 0; i < 2; i++) expect((await cancel(itemIds[0], 1)).status).toBe(200)
    const { items, total_cents } = await detail(sessionId)
    expect(total_cents).toBe(200)
    expect(
      items.map((item: any) => [item.status, item.quantity, item.options[0].name]).sort(),
    ).toEqual([
      ['cancelled', 2, 'Limón'],
      ['ready', 1, 'Limón'],
    ])
    const delivery = (await tasks()).find((task) => task.kind === 'deliver')
    expect(delivery.items.map((item: any) => item.quantity)).toEqual([1])
    // Somebody else had seen more units than there are now.
    expect(answer(await cancel(itemIds[0], 2))).toEqual([409, { error: 'item_changed' }])
  })

  it('ends a delivery only when nothing is left in it, even if claimed', async () => {
    const { itemIds } = await seat([1, 4])
    await ready(...itemIds)
    const [delivery] = await tasks()
    await as('waiter', 'POST', `/tasks/${delivery.id}/claim`)
    await cancel(itemIds[0])
    expect((await tasks())[0].items.map((item: any) => item.id)).toEqual([itemIds[1]])
    await cancel(itemIds[1])
    expect(await tasks()).toEqual([])
    const res = await as('waiter', 'POST', `/tasks/${delivery.id}/complete`)
    expect(answer(res)).toEqual([409, { error: 'task_finished' }])
  })

  it('corrects the bill already asked for', async () => {
    const { itemIds, customer } = await seat([4, 9])
    expect((await call('POST', '/v1/session/bill', customer, { payment_method: 'cash' })).status).toBe(200)
    await cancel(itemIds[1])
    expect((await tasks()).map((task) => [task.kind, task.total_cents])).toEqual([['bill', 200]])
  })

  it('works before the table is confirmed, and leaves it waiting', async () => {
    const { sessionId, itemIds } = await seat([4, 9], { confirmed: false })
    expect((await cancel(itemIds[0])).status).toBe(200)
    expect((await detail(sessionId)).session.status).toBe('pending')
    expect((await tasks())[0].items).toHaveLength(1)
  })

  it('refuses what is served', async () => {
    const { itemIds } = await seat([4])
    await ready(itemIds[0]!)
    const [delivery] = await tasks()
    await as('waiter', 'POST', `/tasks/${delivery.id}/claim`)
    await as('waiter', 'POST', `/tasks/${delivery.id}/complete`)
    expect(answer(await cancel(itemIds[0]))).toEqual([409, { error: 'already_served' }])
    expect(await statuses()).toEqual(['served'])
  })

  it('rejects malformed data', async () => {
    for (const [id, remaining] of [['x', 0], [randomUUID(), -1], [randomUUID(), 1.5], [randomUUID(), null]]) {
      expect((await cancel(id, remaining)).status).toBe(400)
    }
  })
})

describe('moving a group', () => {
  const move = (id: string, table: number) =>
    as('waiter', 'POST', `/sessions/${id}/move`, { table_id: tableId(table) })
  const labels = async () =>
    (await as('waiter', 'GET', '/tables')).body.tables
      .filter((table: any) => table.session)
      .map((table: any) => [table.label, table.session.id])

  it('takes its orders, tasks and phones with it, and frees the table', async () => {
    const { customer, sessionId, itemIds } = await seat([4, 9])
    await ready(itemIds[0]!)
    expect(answer(await move(sessionId, 2))).toEqual([200, { table_label: 'Terraza 2' }])
    // A retry, whose answer had been lost.
    expect(answer(await move(sessionId, 2))).toEqual([200, { table_label: 'Terraza 2' }])

    expect(await labels()).toEqual([['Terraza 2', sessionId]])
    expect((await tasks()).map((task) => task.table_label)).toEqual(['Terraza 2'])
    const kitchen = await as('station', 'GET', '/stations/kitchen/items')
    expect(kitchen.body.items.map((item: any) => item.table_label)).toEqual(['Terraza 2'])
    const view = (await call('GET', '/v1/session', customer)).body
    expect([view.session.table_label, view.items.length]).toEqual(['Terraza 2', 2])

    // Its phone still has the first QR open, where another group sits down.
    const other = await order(newToken(), [4])
    expect(other.body.view.session).toMatchObject({ status: 'pending', table_label: 'Terraza 1' })
    const more = await order(customer, [1])
    expect(more.status).toBe(201)
    expect(more.body.view.session.id).toBe(sessionId)
    expect((await labels()).sort()).toEqual([
      ['Terraza 1', other.body.view.session.id],
      ['Terraza 2', sessionId],
    ])
  })

  it('works before the table is confirmed', async () => {
    const { sessionId } = await seat([4], { confirmed: false })
    expect((await move(sessionId, 2)).status).toBe(200)
    expect((await tasks()).map((t) => [t.kind, t.table_label])).toEqual([
      ['confirm_session', 'Terraza 2'],
    ])
  })

  it('is refused unless the table is free, in use by the merchant, and the group is there', async () => {
    const { sessionId, itemIds } = await seat([4])
    await seat([4], { table: 2 })
    expect(answer(await move(sessionId, 2))).toEqual([409, { error: 'table_in_use' }])
    const NOT_FOUND = [404, { error: 'table_not_found' }]
    expect(answer(await move(sessionId, 4))).toEqual(NOT_FOUND)
    await query('update orders.dining_tables set is_active = false where id = $1', [tableId(3)])
    expect(answer(await move(sessionId, 3))).toEqual(NOT_FOUND)
    await query('update orders.dining_tables set is_active = true where id = $1', [tableId(3)])
    for (const body of [undefined, {}, { table_id: 'x' }]) {
      const res = await as('waiter', 'POST', `/sessions/${sessionId}/move`, body)
      expect(answer(res)).toEqual([400, { error: 'invalid_request' }])
    }
    await as('waiter', 'POST', `/sessions/${sessionId}/close`, { cancel_item_ids: itemIds })
    expect(answer(await move(sessionId, 3))).toEqual([409, { error: 'session_closed' }])
  })
})

describe('kitchen and bar', () => {
  const queue = async (station: string, who: Parameters<typeof as>[0] = 'station') =>
    (await as(who, 'GET', `/stations/${station}/items`)).body.items as any[]
  const send = (action: string, ids: unknown, who: Parameters<typeof as>[0] = 'station') =>
    as(who, 'POST', `/items/${action}`, { item_ids: ids })

  it('shows each station its items of confirmed tables until they are served', async () => {
    await seat([4, 9], { confirmed: false })
    const { sessionId, itemIds } = await seat([1, 9, 4], { table: 2 })
    const res = await as('station', 'GET', '/stations/bar/items')
    expect(res.body.server_time).toEqual(ISO)
    expect(res.body.items).toEqual(
      [
        [itemIds[0], 'Caña de cerveza'],
        [itemIds[2], 'Agua mineral 50 cl'],
      ].map(([id, name]) => ({
        id,
        order_id: expect.any(String),
        session_id: sessionId,
        table_label: 'Terraza 2',
        arrived_at: ISO,
        status: 'pending',
        name,
        quantity: 1,
        options: [],
        notes: null,
      })),
    )
    expect((await queue('kitchen')).map((item) => item.id)).toEqual([itemIds[1]])

    await ready(itemIds[0]!)
    expect((await queue('bar')).map((item) => item.status)).toEqual(['ready', 'pending'])
    const delivery = (await tasks()).find((task) => task.kind === 'deliver')
    await as('waiter', 'POST', `/tasks/${delivery.id}/claim`)
    await as('waiter', 'POST', `/tasks/${delivery.id}/complete`)
    expect((await queue('bar')).map((item) => item.id)).toEqual([itemIds[2]])
  })

  it('puts a table that was confirmed late at the end', async () => {
    const late = await seat([4], { confirmed: false })
    const early = await seat([4], { table: 2 })
    await as('waiter', 'POST', `/sessions/${late.sessionId}/confirm`)
    expect((await queue('bar')).map((item) => item.id)).toEqual([...early.itemIds, ...late.itemIds])
  })

  it('lets a waiter see and prepare only the bar', async () => {
    const { itemIds } = await seat([4, 9])
    const [drink, food] = itemIds as [string, string]
    expect(await queue('bar', 'waiter')).toHaveLength(1)
    const refused = [403, { error: 'forbidden' }]
    expect(answer(await as('waiter', 'GET', '/stations/kitchen/items'))).toEqual(refused)
    for (const action of ['start', 'ready']) {
      expect(answer(await send(action, [drink, food], 'waiter'))).toEqual(refused)
    }
    expect(await statuses()).toEqual(['pending', 'pending'])
    expect((await send('ready', [drink], 'waiter')).status).toBe(200)
    expect(await queue('kitchen', 'manager')).toHaveLength(1)
    expect((await send('ready', [food], 'manager')).status).toBe(200)
  })

  it('moves items forward only, in the order asked, however often it is repeated', async () => {
    const { itemIds } = await seat([4, 4, 9])
    const [a, b, c] = itemIds as [string, string, string]
    const states = async (action: string, ids: string[]) => (await send(action, ids)).body.items
    expect(await states('start', [b, a, b])).toEqual([
      { id: b, status: 'preparing' },
      { id: a, status: 'preparing' },
    ])
    for (let i = 0; i < 2; i++) {
      expect((await states('ready', [a, c])).map((item: any) => item.status)).toEqual(['ready', 'ready'])
    }
    expect((await states('start', [a, b])).map((item: any) => item.status)).toEqual(['ready', 'preparing'])
    await states('ready', [b])
    // One delivery for each station, and the last one joined the bar's.
    expect((await tasks()).map((task) => [task.station, task.items.length]).sort()).toEqual([
      ['bar', 2],
      ['kitchen', 1],
    ])
  })

  it('returns cancelled items as they are', async () => {
    const { sessionId, itemIds } = await seat([4])
    await as('waiter', 'POST', `/sessions/${sessionId}/close`, { cancel_item_ids: itemIds })
    for (const action of ['start', 'ready']) {
      expect(answer(await send(action, itemIds))).toEqual([
        200,
        { items: [{ id: itemIds[0], status: 'cancelled' }] },
      ])
    }
  })

  it('changes nothing if any item is unknown or its table is not confirmed', async () => {
    const { itemIds } = await seat([4])
    const pending = await seat([4], { table: 2, confirmed: false })
    for (const other of [randomUUID(), pending.itemIds[0]]) {
      for (const action of ['start', 'ready']) {
        const res = await send(action, [itemIds[0], other])
        expect(answer(res)).toEqual([404, { error: 'item_not_found' }])
      }
    }
    expect(await statuses()).toEqual(['pending', 'pending'])
  })

  it('rejects malformed data', async () => {
    const tooMany = Array.from({ length: 101 }, () => randomUUID())
    for (const ids of [undefined, null, [], ['x'], 'x', tooMany]) {
      expect((await send('ready', ids)).status, JSON.stringify(ids)).toBe(400)
    }
    expect((await as('station', 'GET', '/stations/terrace/items')).status).toBe(400)
  })
})
