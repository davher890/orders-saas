import { randomUUID } from 'node:crypto'
import { describe, expect, it } from 'vitest'
import app from '../src/index'
import { newPhone } from './push-support'
import { answer, merchantOf, refusal, useStaffApi, userId, type Person } from './staff-support'
import { merchantId, optionId, productId, sectionId, tableId } from './support'

const { as, call, newPerson, onShift, query, ready, seat, supabase, tasks, tokenOf } = useStaffApi()

type Route = {
  method: string
  /** Without /v1. */
  path: string
  /** Built with `id`, or with the id of nothing. */
  url: (id: string) => string
  body?: (id: string) => unknown
  allowed: Person[]
  /** What it answers for an id that does not exist. */
  missing?: string
  /** What it answers when it works, if not 200. */
  status?: number
}

const floor: Person[] = ['waiter', 'manager']
const everyone: Person[] = ['station', ...floor]
const route = (
  allowed: Person[],
  method: string,
  path: string,
  more: Partial<Route> = {},
): Route => ({ method, path, url: (id) => path.replace(':id', id), allowed, ...more })
const forManager = (method: string, path: string, more: Partial<Route> = {}) =>
  route(['manager'], method, `/manager${path}`, more)

const product = (section = sectionId(1)) => ({
  version: 1,
  section_id: section,
  name: 'Café',
  description: null,
  category: 'drink',
  station: 'bar',
  price_cents: 150,
  allergens: [],
  option_groups: [],
})
const itemBody = (id: string) => ({ item_ids: [id] })
const PHONE = newPhone()
const endpointBody = () => ({ endpoint: PHONE.endpoint })
const available = () => ({ is_available: false })

const ROUTES: Route[] = [
  route(everyone, 'GET', '/staff/me'),
  route(floor, 'PUT', '/staff/shift', { body: () => ({ on_shift: true }) }),
  route(everyone, 'PUT', '/staff/orders-pause', { body: () => ({ minutes: 10 }) }),
  route(floor, 'GET', '/staff/tasks'),
  route(floor, 'POST', '/staff/tasks/:id/claim', { missing: 'task_not_found' }),
  route(floor, 'POST', '/staff/tasks/:id/release', { missing: 'task_not_found' }),
  route(floor, 'POST', '/staff/tasks/:id/complete', { missing: 'task_not_found' }),
  route(floor, 'GET', '/staff/push'),
  route(floor, 'PUT', '/staff/push', { body: () => PHONE, status: 204 }),
  route(everyone, 'POST', '/staff/push/remove', { body: endpointBody, status: 204 }),
  route(floor, 'POST', '/staff/push/test', { body: endpointBody }),
  route(floor, 'GET', '/staff/tables'),
  route(floor, 'GET', '/staff/sessions/:id', { missing: 'session_not_found' }),
  route(floor, 'POST', '/staff/sessions/:id/confirm', { missing: 'session_not_found' }),
  route(floor, 'POST', '/staff/sessions/:id/reject', { missing: 'session_not_found' }),
  route(floor, 'POST', '/staff/sessions/:id/move', {
    body: () => ({ table_id: tableId(1) }),
    missing: 'session_not_found',
  }),
  route(floor, 'POST', '/staff/sessions/:id/close', { missing: 'session_not_found' }),
  route(everyone, 'GET', '/staff/stations/:station/items', {
    url: () => '/staff/stations/bar/items',
  }),
  route(floor, 'POST', '/staff/items/cancel', {
    body: (id) => ({ item_id: id, remaining: 0 }),
    missing: 'item_not_found',
  }),
  route(everyone, 'POST', '/staff/items/start', { body: itemBody, missing: 'item_not_found' }),
  route(everyone, 'POST', '/staff/items/ready', { body: itemBody, missing: 'item_not_found' }),

  forManager('GET', '/merchant'),
  forManager('PUT', '/merchant/review-url', { body: () => ({ google_review_url: null }) }),
  forManager('PUT', '/merchant/currency', { body: () => ({ currency: 'EUR' }) }),
  forManager('PUT', '/merchant', { body: () => ({ name: 'Bar La Gaviota Inventada' }) }),
  forManager('GET', '/invitations'),
  forManager('POST', '/invitations', { body: () => ({ role: 'waiter' }) }),
  forManager('DELETE', '/invitations/:id', { missing: 'invitation_not_found' }),
  forManager('GET', '/tables'),
  forManager('POST', '/tables', { body: () => ({ labels: ['Terraza 1'] }) }),
  forManager('PUT', '/tables/:id', { body: () => ({ label: 'X' }), missing: 'table_not_found' }),
  forManager('POST', '/tables/:id/retire', { missing: 'table_not_found' }),
  forManager('POST', '/tables/:id/restore', { missing: 'table_not_found' }),
  forManager('POST', '/tables/:id/renew-qr', {
    body: () => ({ current_qr_token: randomUUID() }),
    missing: 'table_not_found',
  }),
  forManager('GET', '/menu'),
  forManager('PUT', '/sections/order', {
    body: () => ({ ids: [1, 2, 3, 4].map(sectionId) }),
    status: 204,
  }),
  // The only one with an id that can create it.
  forManager('PUT', '/sections/:id', { url: () => `/manager/sections/${sectionId(1)}`, body: () => ({ name: 'Bebidas' }) }),
  forManager('POST', '/sections/:id/retire', { missing: 'section_not_found' }),
  forManager('POST', '/sections/:id/restore', { missing: 'section_not_found' }),
  forManager('PUT', '/sections/:id/products/order', {
    body: () => ({ ids: [] }),
    missing: 'section_not_found',
  }),
  forManager('PUT', '/products/:id', { body: () => product(), missing: 'product_not_found' }),
  forManager('POST', '/products/:id/retire', { missing: 'product_not_found' }),
  forManager('POST', '/products/:id/restore', { missing: 'product_not_found' }),
  forManager('PUT', '/products/:id/availability', { body: available, missing: 'product_not_found' }),
  forManager('PUT', '/sections/:id/english', {
    body: () => ({ name_en: 'Drinks' }),
    missing: 'section_not_found',
  }),
  forManager('PUT', '/products/:id/english', {
    body: () => ({
      version: 1,
      name_en: 'Coffee',
      description_en: null,
      option_groups: [],
      options: [],
    }),
    missing: 'product_not_found',
  }),
  forManager('PUT', '/products/:id/photo', {
    body: () => ({ id: randomUUID(), image: '/9j/' }),
    missing: 'product_not_found',
  }),
  forManager('DELETE', '/products/:id/photo', { missing: 'product_not_found' }),
  forManager('PUT', '/options/:id/availability', { body: available, missing: 'option_not_found' }),
  forManager('GET', '/staff'),
  forManager('POST', '/staff', {
    body: () => ({ id: randomUUID(), name: 'Marta', role: 'waiter' }),
  }),
  forManager('POST', '/staff/:id/access', { missing: 'staff_not_found' }),
  forManager('PUT', '/staff/:id', {
    body: () => ({ role: 'waiter', is_active: true }),
    missing: 'staff_not_found',
  }),
  forManager('GET', '/orders/active'),
  forManager('GET', '/orders/history'),
  forManager('GET', '/stats'),
  // Last, because whoever calls it stops being on the staff.
  route(everyone, 'POST', '/staff/leave', { status: 204 }),
]
/** They need a token, but no merchant. */
const ACCOUNT_ROUTES: [string, string, unknown?][] = [
  ['GET', '/account'],
  ['PUT', '/account', { name: 'Ana' }],
  ['POST', '/account/merchants', { id: randomUUID(), name: 'Bar' }],
  ['POST', '/invitations/accept', { token: 'x' }],
]
/** They need no token, except to sign out. */
const PUBLIC_ROUTES = [
  'POST /auth/sign-up',
  'POST /auth/login',
  'POST /auth/refresh',
  'POST /auth/logout',
  'POST /invitations/lookup',
  'POST /access/lookup',
  'POST /access/redeem',
]
/** With the phone's own token: see session.test.ts and requests.test.ts. */
const CUSTOMER_ROUTES = [
  'GET /t/:qr_token/menu',
  'POST /t/:qr_token/orders',
  'POST /t/:qr_token/join',
  'GET /photos/:id',
  'GET /session',
  'POST /session/bill',
]
/** With the key of whoever prepares the mailings: see emails.test.ts. */
const EMAIL_ROUTES = ['POST /internal/email-links', 'GET /internal/email-unsubscribes']
const named = ROUTES.map((each) => [`${each.method} ${each.path}`, each] as const)
const send = (
  { method, url, body }: Route,
  token: string | undefined,
  merchant?: string,
  id: string = randomUUID(),
) => call(method, `/v1${url(id)}`, token, body?.(id), merchant)

describe('every route', () => {
  it('is in one of the lists above', () => {
    const registered = app.routes
      .filter((each) => each.path.startsWith('/v1/'))
      .map((each) => `${each.method} ${each.path.replace('/v1', '')}`)
    const listed = [
      ...named.map(([name]) => name),
      ...ACCOUNT_ROUTES.map(([method, path]) => `${method} ${path}`),
      ...PUBLIC_ROUTES,
      ...CUSTOMER_ROUTES,
      ...EMAIL_ROUTES,
    ]
    expect([...new Set(registered)].sort()).toEqual(listed.sort())
  })
})

describe('every staff route', () => {
  it.each(named)('requires an active staff member of that merchant: %s', async (_name, each) => {
    const anonymous = await send(each, undefined, merchantId(1))
    expect(answer(anonymous)).toEqual(refusal(401, 'session_expired'))
    expect(anonymous.headers.get('Cache-Control')).toBe('no-store')

    const stranger = await newPerson()
    const NOT_STAFF = refusal(403, 'not_staff')
    expect(answer(await send(each, stranger.token, merchantId(1)))).toEqual(NOT_STAFF)
    // Another merchant, and one that does not exist.
    expect(answer(await send(each, tokenOf('manager'), merchantId(2)))).toEqual(NOT_STAFF)
    expect(answer(await send(each, tokenOf('manager'), randomUUID()))).toEqual(NOT_STAFF)

    await query('update orders.staff_members set is_active = false')
    expect(answer(await send(each, tokenOf('manager'), merchantId(1)))).toEqual(NOT_STAFF)
  })

  it.each(named)('requires a well-formed merchant: %s', async (_name, each) => {
    for (const merchant of [undefined, '', 'x', `${merchantId(1)}, ${merchantId(2)}`]) {
      const res = await send(each, tokenOf('manager'), merchant)
      expect(answer(res), merchant).toEqual(refusal(400, 'invalid_request'))
    }
  })

  it.each(named)('is only for its roles: %s', async (_name, each) => {
    await onShift('manager')
    // So that the manager can leave too.
    await query(
      `insert into orders.staff_members (merchant_id, user_id, display_name, role)
       select $1, user_id, display_name, 'manager' from orders.accounts where user_id = $2
       on conflict (merchant_id, user_id) do update set is_active = true`,
      [merchantId(1), userId('otherWaiter')],
    )
    for (const who of everyone) {
      const res = await send(each, tokenOf(who), merchantId(1))
      const expected = !each.allowed.includes(who)
        ? refusal(403, 'forbidden')
        : each.missing
          ? refusal(404, each.missing)
          : each.status === 204
            ? [204, undefined]
            : [200, expect.anything()]
      expect(answer(res), who).toEqual(expected)
      expect(res.headers.get('Cache-Control')).toBe('no-store')
    }
  })

  it('takes the role from the merchant of the request, not from another', async () => {
    // The same person is a waiter at the first merchant and manages the second.
    const token = tokenOf('waiter2')
    for (const [, each] of named.filter(([, { allowed }]) => !allowed.includes('waiter'))) {
      expect(answer(await send(each, token, merchantId(1))), each.path).toEqual(
        refusal(403, 'forbidden'),
      )
    }
    const names = async (merchant: string) =>
      (await call('GET', '/v1/manager/tables', token, undefined, merchant)).body
    expect(await names(merchantId(1))).toEqual({ error: 'forbidden' })
    expect((await names(merchantId(2))).tables.map((t: any) => t.label)).toEqual(['Mesa 1'])
    expect((await as('waiter2', 'GET', '/me')).body.role).toBe('waiter')
    expect((await as('otherManager', 'GET', '/me')).body.role).toBe('manager')
  })
})

describe('every account route', () => {
  it.each(ACCOUNT_ROUTES)('requires a token: %s %s', async (method, path, body) => {
    for (const token of [undefined, 'a.b.c', supabase.openSession(randomUUID(), -1).access_token]) {
      const res = await call(method, `/v1${path}`, token, body)
      expect(answer(res)).toEqual(refusal(401, 'session_expired'))
      expect(res.headers.get('Cache-Control')).toBe('no-store')
    }
  })
})

describe('another merchant', () => {
  /** Everything stored about the first merchant, whose rows nobody else may change. */
  const snapshot = async () => {
    const tables = await query(
      `select table_name as name from information_schema.columns
       where table_schema = 'orders' and column_name = 'merchant_id' order by 1`,
    )
    const rows: Record<string, unknown[]> = {
      merchants: await query('select * from orders.merchants where id = $1', [merchantId(1)]),
    }
    for (const { name } of tables) {
      rows[name] = await query(`select * from orders.${name} where merchant_id = $1 order by id`, [
        merchantId(1),
      ])
    }
    return rows
  }

  it('gets the same answer as for something that does not exist, and changes nothing', async () => {
    const pending = await seat([4], { table: 2, confirmed: false })
    const open = await seat([4, 4])
    await ready(open.itemIds[0]!)
    await onShift('otherManager')
    const invitation = await call(
      'POST',
      '/v1/manager/invitations',
      tokenOf('manager'),
      { role: 'waiter' },
      merchantId(1),
    )
    const before = await snapshot()
    expect(before.staff_invitations).not.toHaveLength(0)
    const ids: Record<string, string[]> = {
      task_not_found: (await tasks()).map((task) => task.id),
      session_not_found: [pending.sessionId, open.sessionId],
      item_not_found: open.itemIds,
      invitation_not_found: [invitation.body.id],
      table_not_found: [tableId(1), tableId(3)],
      section_not_found: [sectionId(1)],
      product_not_found: [productId(1), productId(15)],
      option_not_found: [optionId(1)],
      staff_not_found: ['70000000-0000-4000-8000-000000000001'],
    }
    const withId = ROUTES.filter((each) => each.missing)
    expect(withId).toHaveLength(ROUTES.filter((each) => each.path.includes(':id')).length + 2)
    for (const each of withId) {
      for (const id of ids[each.missing!]!) {
        const res = await send(each, tokenOf('otherManager'), merchantId(2), id)
        expect(answer(res), each.path).toEqual(refusal(404, each.missing!))
      }
    }
    expect(await snapshot()).toEqual(before)
  })

  it('cannot use its ids inside a request about its own things', async () => {
    const before = await snapshot()
    const manage = (method: string, path: string, body: unknown) =>
      call(method, `/v1/manager${path}`, tokenOf('otherManager'), body, merchantOf('otherManager'))
    const own = (change: object) =>
      manage('PUT', `/products/${productId(16)}`, { ...product(sectionId(5)), ...change })
    const group = (id: string, option: string) => ({
      option_groups: [
        {
          id,
          name: 'Tipo',
          min_choices: 0,
          max_choices: 1,
          options: [{ id: option, name: 'Solo', price_delta_cents: 0, allergens: [] }],
        },
      ],
    })
    const CONFLICT = refusal(409, 'request_conflict')
    const CHANGED = refusal(409, 'menu_changed')
    const theirGroup = '50000000-0000-4000-8000-000000000001'
    const theirQr = 'a0000000-0000-4000-8000-000000000001'

    expect(answer(await own({ section_id: sectionId(1) }))).toEqual(refusal(404, 'section_not_found'))
    expect(answer(await own(group(theirGroup, randomUUID())))).toEqual(CONFLICT)
    expect(answer(await own(group(randomUUID(), optionId(1))))).toEqual(CONFLICT)
    expect(
      answer(await manage('PUT', `/products/${productId(1)}`, { ...product(sectionId(5)), version: null })),
    ).toEqual(CONFLICT)
    expect(answer(await manage('PUT', `/sections/${sectionId(1)}`, { name: 'Mía' }))).toEqual(CONFLICT)
    for (const ids of [[sectionId(1)], [sectionId(5), sectionId(1)]]) {
      expect(answer(await manage('PUT', '/sections/order', { ids }))).toEqual(CHANGED)
    }
    for (const ids of [[productId(1)], [productId(16), productId(1)]]) {
      const res = await manage('PUT', `/sections/${sectionId(5)}/products/order`, { ids })
      expect(answer(res)).toEqual(CHANGED)
    }
    const renewed = await manage('POST', `/tables/${tableId(4)}/renew-qr`, {
      current_qr_token: theirQr,
    })
    expect(renewed.body.qr_token).toBe('a0000000-0000-4000-8000-000000000004')
    // The product of the second merchant was not left half saved.
    expect(await query('select name_es, version from orders.products where id = $1', [productId(16)])).toEqual(
      [{ name_es: 'Tostada con tomate', version: 1 }],
    )
    expect(await snapshot()).toEqual(before)
  })

  it('sees none of it in the lists', async () => {
    const { itemIds } = await seat([4, 9])
    await ready(itemIds[0]!)
    const closed = await seat([4], { table: 2, confirmed: false })
    await as('waiter', 'POST', `/sessions/${closed.sessionId}/reject`)

    expect((await as('otherManager', 'GET', '/tasks')).body.tasks).toEqual([])
    expect((await as('otherManager', 'GET', '/tables')).body.tables).toEqual([
      { id: tableId(4), label: 'Mesa 1', session: null },
    ])
    for (const station of ['bar', 'kitchen']) {
      const res = await as('otherStation', 'GET', `/stations/${station}/items`)
      expect(res.body.items).toEqual([])
    }
    const read = async (path: string) =>
      (await call('GET', `/v1/manager${path}`, tokenOf('otherManager'), undefined, merchantId(2))).body
    expect((await read('/orders/active')).sessions).toEqual([])
    expect((await read('/orders/history')).sessions).toEqual([])
    expect((await read('/invitations')).invitations).toEqual([])
    expect((await read('/menu')).sections.map((s: any) => s.id)).toEqual([sectionId(5)])
    expect((await read('/staff')).staff).toHaveLength(3)
  })

  it('cannot get its items through a list that also has some of its own', async () => {
    const mine = await seat([4])
    await onShift('otherWaiter')
    const other = await call('POST', '/v1/t/a0000000-0000-4000-8000-000000000004/orders', 'A'.repeat(43), {
      client_request_id: randomUUID(),
      expected_total_cents: 300,
      items: [{ product_id: productId(16), quantity: 1 }],
    })
    await as('otherWaiter', 'POST', `/sessions/${other.body.view.session.id}/confirm`)
    const theirs = other.body.view.items[0].id
    const mixed = await as('otherStation', 'POST', '/items/ready', { item_ids: [theirs, mine.itemIds[0]] })
    expect([mixed.status, mixed.body]).toEqual([404, { error: 'item_not_found' }])
    const alone = await as('otherStation', 'POST', '/items/ready', { item_ids: [theirs] })
    expect(alone.body).toEqual({ items: [{ id: theirs, status: 'ready' }] })
  })
})
