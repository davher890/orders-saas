import { afterEach, describe, expect, it } from 'vitest'
import { staffId, useStaffApi } from './staff-support'
import { newToken, tableId } from './support'

const { as, expectConsistent, onShift, order, query, race, ready, seat, statuses, tasks } =
  useStaffApi()

type Who = Parameters<typeof as>[0]
const claim = (who: Who, id: string) => as(who, 'POST', `/tasks/${id}/claim`)
const release = (who: Who, id: string) => as(who, 'POST', `/tasks/${id}/release`)
const complete = (who: Who, id: string) => as(who, 'POST', `/tasks/${id}/complete`)
const confirm = (id: string) => as('waiter', 'POST', `/sessions/${id}/confirm`)
const reject = (id: string) => as('manager', 'POST', `/sessions/${id}/reject`)
const close = (id: string, items: string[]) =>
  as('waiter', 'POST', `/sessions/${id}/close`, { cancel_item_ids: items })
const markReady = (ids: string[], who: Who = 'station') =>
  as(who, 'POST', '/items/ready', { item_ids: ids })
const endShift = (who: Who) => as(who, 'PUT', '/shift', { on_shift: false })
const session = (id: string) => ({ table: 'table_sessions' as const, id })
const task = (id: string) => ({ table: 'service_tasks' as const, id })

afterEach(expectConsistent)

describe('two people, one task', () => {
  it('has one winner, and the other is told who', async () => {
    await seat([4], { confirmed: false })
    await onShift('waiter2')
    const [alert] = await tasks()
    const [first, second] = await race(
      task(alert.id),
      () => claim('waiter', alert.id),
      () => claim('waiter2', alert.id),
    )
    expect(first.status).toBe(200)
    expect([second.status, second.body]).toEqual([
      409,
      { error: 'already_claimed', claimed_by: { id: staffId('waiter'), name: 'Camarera de prueba' } },
    ])
  })

  it('has one winner among 20 requests at once', async () => {
    await seat([4], { confirmed: false })
    await onShift('waiter2')
    const [alert] = await tasks()
    const results = await Promise.all(
      Array.from({ length: 20 }, (_, i) => claim(i % 2 ? 'waiter' : 'waiter2', alert.id)),
    )
    // Half of them are repeats by the winner.
    expect(results.map((res) => res.status).sort()).toEqual([
      ...Array(10).fill(200),
      ...Array(10).fill(409),
    ])
    expect(new Set(results.map((res) => res.body.claimed_by.id)).size).toBe(1)
  })

  it('leaves nothing claimed by somebody who goes off shift', async () => {
    await seat([4], { confirmed: false })
    const [alert] = await tasks()
    const staff = { table: 'staff_members' as const, id: staffId('waiter') }
    const [claimed, ended] = await race(
      staff,
      () => claim('waiter', alert.id),
      () => endShift('waiter'),
    )
    expect([claimed.status, ended.body.released_tasks]).toEqual([200, 1])

    await onShift('waiter')
    const [endedFirst, refused] = await race(
      staff,
      () => endShift('waiter'),
      () => claim('waiter', alert.id),
    )
    expect(endedFirst.body.released_tasks).toBe(0)
    expect([refused.status, refused.body]).toEqual([409, { error: 'not_on_shift' }])
  })

  it('merges a release with the other delivery unless it is claimed first', async () => {
    const { itemIds } = await seat([4, 4])
    await onShift('waiter2')
    await ready(itemIds[0]!)
    const [mine] = await tasks()
    await claim('waiter', mine.id)
    await ready(itemIds[1]!)
    const other = (await tasks()).find((t) => t.status === 'open')
    const [claimed, released] = await race(
      task(other.id),
      () => claim('waiter2', other.id),
      () => release('waiter', mine.id),
    )
    expect([claimed.status, released.body]).toEqual([200, { task_id: mine.id }])
    expect((await tasks()).map((t) => t.status).sort()).toEqual(['claimed', 'open'])
  })
})

describe('items that become ready', () => {
  it('end in one delivery when two people mark them at once', async () => {
    const { sessionId, itemIds } = await seat([4, 4])
    const [one, two] = await race(
      session(sessionId),
      () => markReady([itemIds[0]!]),
      () => markReady([itemIds[1]!], 'waiter'),
    )
    expect([one.status, two.status]).toEqual([200, 200])
    expect((await tasks()).map((t) => t.items.length)).toEqual([2])
  })

  it('go to a new delivery if the open one is claimed first', async () => {
    const { itemIds } = await seat([4, 4])
    await ready(itemIds[0]!)
    const [delivery] = await tasks()
    const [claimed] = await race(
      task(delivery.id),
      () => claim('waiter', delivery.id),
      () => markReady([itemIds[1]!]),
    )
    expect(claimed.body.items).toHaveLength(1)
    expect((await tasks()).map((t) => [t.status, t.items.length])).toEqual([
      ['claimed', 1],
      ['open', 1],
    ])
  })

  it('are in the answer to a claim that comes just after', async () => {
    const { itemIds } = await seat([4, 4])
    await ready(itemIds[0]!)
    const [delivery] = await tasks()
    const [, claimed] = await race(
      task(delivery.id),
      () => markReady([itemIds[1]!]),
      () => claim('waiter', delivery.id),
    )
    expect(claimed.body.items.map((item: any) => item.id)).toEqual(itemIds)
  })

  it.each([true, false])('are not served by a delivery being completed (ready first: %s)', async (readyFirst) => {
    const { sessionId, itemIds } = await seat([4, 4])
    await ready(itemIds[0]!)
    const [delivery] = await tasks()
    await claim('waiter', delivery.id)
    const mark = () => markReady([itemIds[1]!])
    const finish = () => complete('waiter', delivery.id)
    const results = await (readyFirst
      ? race(session(sessionId), mark, finish)
      : race(session(sessionId), finish, mark))
    expect(results.map((res) => res.status)).toEqual([200, 200])
    expect(await statuses()).toEqual(['served', 'ready'])
  })
})

describe('moving a group', () => {
  const move = (id: string, table: number) =>
    as('waiter', 'POST', `/sessions/${id}/move`, { table_id: tableId(table) })
  const table = (n: number) => ({ table: 'dining_tables' as const, id: tableId(n) })

  it.each([true, false])('never shares the table with who sits there (move first: %s)', async (first) => {
    const { sessionId } = await seat([4])
    const go = () => move(sessionId, 2)
    const sit = () => order(newToken(), [4], 2)
    const results = await (first ? race(table(2), go, sit) : race(table(2), sit, go))
    // Moved first, the new phone adds to the table, as any other that arrives later.
    expect(results.map((res) => res.status)).toEqual(first ? [200, 201] : [201, 409])
    const sessions = await query(`select 1 from orders.table_sessions where status <> 'closed'`)
    expect(sessions).toHaveLength(first ? 1 : 2)
  })

  it('leaves behind a new phone that orders at the first table meanwhile', async () => {
    const { sessionId } = await seat([4])
    const [moved, ordered] = await race(
      session(sessionId),
      () => move(sessionId, 2),
      () => order(newToken(), [4]),
    )
    expect([moved.status, ordered.status]).toEqual([200, 201])
    expect(ordered.body.view.session).toMatchObject({ status: 'pending', table_label: 'Terraza 1' })
    expect(ordered.body.view.session.id).not.toBe(sessionId)
  })

  it('takes only one of two groups', async () => {
    const one = await seat([4])
    const two = await seat([4], { table: 2 })
    const results = await race(
      table(3),
      () => move(one.sessionId, 3),
      () => move(two.sessionId, 3),
    )
    expect(results.map((res) => res.status)).toEqual([200, 409])
  })
})

describe('closing a table', () => {
  it('refuses a customer order that arrives just after', async () => {
    const { sessionId, itemIds, customer } = await seat([4])
    const [closed, ordered] = await race(
      session(sessionId),
      () => close(sessionId, itemIds),
      () => order(customer, [4]),
    )
    expect([closed.status, ordered.status]).toEqual([200, 410])
    expect(await query('select 1 from orders.orders')).toHaveLength(1)
  })

  it('is refused if a customer order arrives just before', async () => {
    const { sessionId, itemIds, customer } = await seat([4])
    const [ordered, refused] = await race(
      session(sessionId),
      () => order(customer, [1]),
      () => close(sessionId, itemIds),
    )
    expect([ordered.status, refused.status]).toEqual([201, 409])
    expect(refused.body.error).toBe('unserved_items')
    expect(refused.body.items.map((item: any) => item.name)).toEqual([
      'Agua mineral 50 cl',
      'Caña de cerveza',
    ])
  })

  it.each([true, false])('leaves no delivery behind (ready first: %s)', async (readyFirst) => {
    const { sessionId, itemIds } = await seat([4])
    const mark = () => markReady(itemIds)
    const end = () => close(sessionId, itemIds)
    const results = await (readyFirst
      ? race(session(sessionId), mark, end)
      : race(session(sessionId), end, mark))
    expect(results.map((res) => res.status)).toEqual([200, 200])
    expect(await statuses()).toEqual(['cancelled'])
    expect(await tasks()).toEqual([])
  })
})

describe('confirming and rejecting a table at once', () => {
  it('confirms it if that came first', async () => {
    const { sessionId } = await seat([4], { confirmed: false })
    const [confirmed, refused] = await race(
      session(sessionId),
      () => confirm(sessionId),
      () => reject(sessionId),
    )
    expect(confirmed.body).toEqual({ status: 'open' })
    expect([refused.status, refused.body]).toEqual([409, { error: 'not_pending' }])
  })

  it('rejects it if that came first', async () => {
    const { sessionId } = await seat([4], { confirmed: false })
    const [rejected, refused] = await race(
      session(sessionId),
      () => reject(sessionId),
      () => confirm(sessionId),
    )
    expect(rejected.body).toEqual({ status: 'closed' })
    expect([refused.status, refused.body]).toEqual([409, { error: 'session_closed' }])
  })

  it.each([true, false])('flags a phone only if it joined afterwards (order first: %s)', async (orderFirst) => {
    const { sessionId } = await seat([4], { confirmed: false })
    const join = () => order(newToken(), [4])
    const accept = () => confirm(sessionId)
    const results = await (orderFirst
      ? race(session(sessionId), join, accept)
      : race(session(sessionId), accept, join))
    expect(results.map((res) => res.status).sort()).toEqual([200, 201])
    const { items } = (await as('waiter', 'GET', `/sessions/${sessionId}`)).body
    expect(items.map((item: any) => item.first_order_of_new_phone)).toEqual([false, !orderFirst])
  })

  it('gives a new phone a new session if the old one is being rejected', async () => {
    const { sessionId } = await seat([4], { confirmed: false })
    const [, ordered] = await race(
      session(sessionId),
      () => reject(sessionId),
      () => order(newToken(), [4]),
    )
    expect(ordered.status).toBe(201)
    expect(ordered.body.view.session.status).toBe('pending')
    expect(ordered.body.view.session.id).not.toBe(sessionId)
  })
})

describe('cancelling an item at the same time as something else', () => {
  const cancel = (id: string, remaining = 0) =>
    as('waiter', 'POST', '/items/cancel', { item_id: id, remaining })

  it('leaves no empty delivery when the kitchen finishes it', async () => {
    for (const cancelFirst of [true, false]) {
      const { sessionId, itemIds } = await seat([9], { table: cancelFirst ? 1 : 2 })
      const steps = [() => cancel(itemIds[0]!), () => markReady(itemIds)]
      const [one, two] = cancelFirst ? steps : steps.reverse()
      const results = await race(session(sessionId), one!, two!)
      expect(results.map((res) => res.status)).toEqual([200, 200])
    }
    expect(await statuses()).toEqual(['cancelled', 'cancelled'])
    expect(await tasks()).toEqual([])
  })

  it('takes the units off once when two people do it', async () => {
    const { sessionId, itemIds } = await seat([4])
    await query('update orders.order_items set quantity = 3 where id = $1', [itemIds[0]])
    const results = await race(
      session(sessionId),
      () => cancel(itemIds[0]!, 2),
      () => cancel(itemIds[0]!, 2),
    )
    expect(results.map((res) => res.status)).toEqual([200, 200])
    const rows = await query('select status, quantity from orders.order_items order by quantity')
    expect(rows).toEqual([
      { status: 'cancelled', quantity: 1 },
      { status: 'pending', quantity: 2 },
    ])
  })
})
