import { randomUUID } from 'node:crypto'
import { afterEach, expect, it } from 'vitest'
import { useStaffApi } from './staff-support'
import { newToken } from './support'

const { call, expectConsistent, supabase } = useStaffApi()

afterEach(expectConsistent)

it('goes from signing up to seeing the first table in the history', async () => {
  const signUp = async (name: string, email: string) => {
    const res = await call('POST', '/v1/auth/sign-up', undefined, {
      name,
      email,
      password: 'a long password',
    })
    expect(res.status).toBe(200)
    expect(res.body.account).toEqual({ name, merchants: [] })
    return (method: string, path: string, body?: unknown, merchant?: string) =>
      send(res.body.access_token, method, path, body, merchant)
  }
  const send = async (token: string, method: string, path: string, body?: unknown, merchant?: string) => {
    const res = await call(method, `/v1${path}`, token, body, merchant)
    expect(res.status, `${method} ${path}`).toBeLessThan(300)
    return res.body
  }

  // Marta opens a bar.
  const marta = await signUp('Marta', 'marta@example.com')
  const bar = randomUUID()
  await marta('POST', '/account/merchants', { id: bar, name: 'Bar de Marta' })
  const manage = (method: string, path: string, body?: unknown) =>
    marta(method, `/manager${path}`, body, bar)
  const [printed] = (await manage('POST', '/tables', { labels: ['Terraza 1', 'Terraza 2'] })).created
  const table = await manage('POST', `/tables/${printed.id}/renew-qr`, {
    current_qr_token: printed.qr_token,
  })
  const [section, coffee, espresso] = [randomUUID(), randomUUID(), randomUUID()]
  await manage('PUT', `/sections/${section}`, { name: 'Cafés' })
  await manage('PUT', `/products/${coffee}`, {
    version: null,
    section_id: section,
    name: 'Café',
    description: null,
    category: 'drink',
    station: 'bar',
    price_cents: 150,
    allergens: [],
    option_groups: [
      {
        id: randomUUID(),
        name: 'Tipo',
        min_choices: 1,
        max_choices: 1,
        options: [{ id: espresso, name: 'Solo', price_delta_cents: 0, allergens: [] }],
      },
    ],
  })

  // Luis joins with a link and starts his shift.
  const { token } = await manage('POST', '/invitations', { role: 'waiter' })
  expect((await call('POST', '/v1/invitations/lookup', undefined, { token })).body).toMatchObject({
    merchant_name: 'Bar de Marta',
    role: 'waiter',
  })
  const luis = await signUp('Luis', 'luis@example.com')
  expect(await luis('POST', '/invitations/accept', { token })).toEqual({
    id: bar,
    name: 'Bar de Marta',
    role: 'waiter',
  })
  const work = (method: string, path: string, body?: unknown) =>
    luis(method, `/staff${path}`, body, bar)
  const menu = async () => (await call('GET', `/v1/t/${table.qr_token}/menu`)).body
  expect((await menu()).accepting_orders).toBe(false)
  await work('PUT', '/shift', { on_shift: true })

  // A customer scans the new QR and orders.
  const customer = newToken()
  expect(await menu()).toMatchObject({
    merchant: { name: 'Bar de Marta' },
    table: { label: 'Terraza 1' },
    accepting_orders: true,
    sections: [{ name: { es: 'Cafés' }, products: [{ id: coffee, name: { es: 'Café' } }] }],
  })
  const { view } = await send(customer, 'POST', `/t/${table.qr_token}/orders`, {
    client_request_id: randomUUID(),
    expected_total_cents: 300,
    items: [{ product_id: coffee, quantity: 2, option_ids: [espresso] }],
  })
  await work('POST', `/sessions/${view.session.id}/confirm`)
  expect((await manage('GET', '/orders/active')).sessions).toMatchObject([
    { id: view.session.id, status: 'open', confirmed_by_name: 'Luis', total_cents: 300 },
  ])
  await work('POST', '/items/ready', { item_ids: [view.items[0].id] })
  const [delivery] = (await work('GET', '/tasks')).tasks
  await work('POST', `/tasks/${delivery.id}/claim`)
  await work('POST', `/tasks/${delivery.id}/complete`)
  await work('POST', `/sessions/${view.session.id}/close`)

  expect((await manage('GET', '/orders/active')).sessions).toEqual([])
  expect((await manage('GET', '/orders/history')).sessions).toMatchObject([
    {
      id: view.session.id,
      table_label: 'Terraza 1',
      confirmed_by_name: 'Luis',
      closed_by_name: 'Luis',
      rejected: false,
      total_cents: 300,
      items: [{ name: 'Café', quantity: 2, status: 'served', options: [{ name: 'Solo' }] }],
    },
  ])
  expect((await manage('GET', '/staff')).staff.map((each: any) => each.name)).toEqual(['Luis', 'Marta'])
  expect(supabase.signUps).toHaveLength(2)
})
