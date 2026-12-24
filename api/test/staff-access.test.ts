import { randomUUID } from 'node:crypto'
import { describe, expect, it } from 'vitest'
import app from '../src/index'
import { staffId, useStaffApi, userId, type Person } from './staff-support'
import { merchantId } from './support'

const { as, call, onShift, query, ready, seat, supabase, tasks } = useStaffApi()

type Route = {
  method: string
  path: string
  /** With `:id` replaced by `id`, or by the id of nothing. */
  url: (id?: string) => string
  body?: (id?: string) => unknown
  allowed: Person[]
  /** What it answers for an id that does not exist. */
  missing?: string
}

const floor: Person[] = ['waiter', 'manager']
const everyone: Person[] = ['station', ...floor]
const byId = (path: string, missing: string): Route => ({
  method: 'POST',
  path,
  url: (id = randomUUID()) => path.replace(':id', id),
  allowed: floor,
  missing,
})
const items = (path: string): Route => ({
  method: 'POST',
  path,
  url: () => path,
  body: (id = randomUUID()) => ({ item_ids: [id] }),
  allowed: everyone,
  missing: 'item_not_found',
})

const ROUTES: Route[] = [
  { method: 'GET', path: '/me', url: () => '/me', allowed: everyone },
  { method: 'PUT', path: '/shift', url: () => '/shift', body: () => ({ on_shift: true }), allowed: floor },
  { method: 'GET', path: '/tasks', url: () => '/tasks', allowed: floor },
  byId('/tasks/:id/claim', 'task_not_found'),
  byId('/tasks/:id/release', 'task_not_found'),
  byId('/tasks/:id/complete', 'task_not_found'),
  { method: 'GET', path: '/tables', url: () => '/tables', allowed: floor },
  { ...byId('/sessions/:id', 'session_not_found'), method: 'GET' },
  byId('/sessions/:id/confirm', 'session_not_found'),
  byId('/sessions/:id/reject', 'session_not_found'),
  byId('/sessions/:id/close', 'session_not_found'),
  {
    method: 'GET',
    path: '/stations/:station/items',
    url: () => '/stations/bar/items',
    allowed: everyone,
  },
  items('/items/start'),
  items('/items/ready'),
]
const named = ROUTES.map((route) => [`${route.method} ${route.path}`, route] as const)

describe('every staff route', () => {
  it('is in the table above, except the three that handle the session', () => {
    const registered = app.routes
      .filter((route) => route.path.startsWith('/v1/staff') && route.method !== 'ALL')
      .map((route) => `${route.method} ${route.path.replace('/v1/staff', '')}`)
    const session = ['POST /login', 'POST /refresh', 'POST /logout']
    expect([...new Set(registered)].sort()).toEqual([...named.map(([name]) => name), ...session].sort())
  })

  it.each(named)('requires an active staff member: %s', async (_name, route) => {
    const send = (token?: string) =>
      call(route.method, `/v1/staff${route.url()}`, token, route.body?.())
    const anonymous = await send()
    expect([anonymous.status, anonymous.body]).toEqual([401, { error: 'session_expired' }])
    expect(anonymous.headers.get('Cache-Control')).toBe('no-store')

    const stranger = await send(supabase.openSession(randomUUID()).access_token)
    expect([stranger.status, stranger.body]).toEqual([403, { error: 'not_staff' }])

    await query('update orders.staff_members set is_active = false')
    const former = await send(supabase.openSession(userId('manager')).access_token)
    expect([former.status, former.body]).toEqual([403, { error: 'not_staff' }])
  })

  it.each(named)('is only for its roles: %s', async (_name, route) => {
    await onShift('manager')
    for (const who of everyone) {
      const res = await as(who, route.method, route.url(), route.body?.())
      const expected = !route.allowed.includes(who)
        ? [403, { error: 'forbidden' }]
        : route.missing
          ? [404, { error: route.missing }]
          : [200, expect.anything()]
      expect([res.status, res.body], who).toEqual(expected)
      expect(res.headers.get('Cache-Control')).toBe('no-store')
    }
  })
})

describe('another merchant', () => {
  /** Everything stored about the first merchant's service. */
  const snapshot = async () => ({
    sessions: await query('select * from orders.table_sessions order by id'),
    tasks: await query('select * from orders.service_tasks order by id'),
    items: await query('select * from orders.order_items order by id'),
  })

  it('gets the same answer as for something that does not exist, and changes nothing', async () => {
    const pending = await seat([4], { table: 2, confirmed: false })
    const open = await seat([4, 4])
    await ready(open.itemIds[0]!)
    await query(`update orders.staff_members set role = 'manager' where merchant_id = $1`, [
      merchantId(2),
    ])
    await onShift('otherWaiter')
    const before = await snapshot()
    const ids = {
      task_not_found: (await tasks()).map((task) => task.id),
      session_not_found: [pending.sessionId, open.sessionId],
      item_not_found: open.itemIds,
    }
    const byResource = ROUTES.filter((route) => route.missing)
    expect(byResource).toHaveLength(9)
    for (const route of byResource) {
      for (const id of ids[route.missing as keyof typeof ids]) {
        const res = await as('otherWaiter', route.method, route.url(id), route.body?.(id))
        expect([res.status, res.body], route.path).toEqual([404, { error: route.missing }])
      }
    }
    expect(await snapshot()).toEqual(before)
  })

  it('sees none of it in the lists', async () => {
    const { itemIds } = await seat([4, 9])
    await ready(itemIds[0]!)
    await query(`update orders.staff_members set role = 'manager' where id = $1`, [
      staffId('otherWaiter'),
    ])
    expect((await as('otherWaiter', 'GET', '/tasks')).body.tasks).toEqual([])
    expect((await as('otherWaiter', 'GET', '/tables')).body.tables).toEqual([
      { id: '20000000-0000-4000-8000-000000000004', label: 'Mesa 1', session: null },
    ])
    for (const station of ['bar', 'kitchen']) {
      const res = await as('otherStation', 'GET', `/stations/${station}/items`)
      expect(res.body.items).toEqual([])
    }
  })

  it('cannot get its items through a list that also has some of its own', async () => {
    const mine = await seat([4])
    await onShift('otherWaiter')
    const other = await call('POST', '/v1/t/a0000000-0000-4000-8000-000000000004/orders', 'A'.repeat(43), {
      client_request_id: randomUUID(),
      expected_total_cents: 300,
      items: [{ product_id: '40000000-0000-4000-8000-000000000016', quantity: 1 }],
    })
    await as('otherWaiter', 'POST', `/sessions/${other.body.view.session.id}/confirm`)
    const theirs = other.body.view.items[0].id
    const mixed = await as('otherStation', 'POST', '/items/ready', { item_ids: [theirs, mine.itemIds[0]] })
    expect([mixed.status, mixed.body]).toEqual([404, { error: 'item_not_found' }])
    const alone = await as('otherStation', 'POST', '/items/ready', { item_ids: [theirs] })
    expect(alone.body).toEqual({ items: [{ id: theirs, status: 'ready' }] })
  })
})
