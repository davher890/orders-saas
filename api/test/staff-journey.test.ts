import { afterEach, expect, it } from 'vitest'
import { email, useStaffApi } from './staff-support'
import { newToken } from './support'

const { call, expectConsistent, order, supabase } = useStaffApi()

afterEach(expectConsistent)

it('serves a table from its first order until it is closed', async () => {
  const signIn = async (who: 'waiter' | 'station') => {
    const res = await call('POST', '/v1/auth/login', undefined, {
      email: email(who),
      password: supabase.password,
    })
    expect(res.status).toBe(200)
    return async (method: string, path: string, body?: unknown) => {
      const answer = await call(
        method,
        `/v1/staff${path}`,
        res.body.access_token,
        body,
        res.body.account.merchants[0].id,
      )
      expect(answer.status, path).toBe(200)
      return answer.body
    }
  }
  const waiter = await signIn('waiter')
  const station = await signIn('station')
  const customer = newToken()
  const customerSees = async () =>
    (await call('GET', '/v1/session', customer)).body.items.map((item: any) => item.status)

  // The first order waits for a waiter, and no station sees it.
  const ordered = await order(customer, [1, 9])
  const sessionId = ordered.body.view.session.id
  expect((await station('GET', '/stations/bar/items')).items).toEqual([])
  const [alert] = (await waiter('GET', '/tasks')).tasks
  expect(alert).toMatchObject({ kind: 'confirm_session', table_label: 'Terraza 1' })
  await waiter('POST', `/tasks/${alert.id}/claim`)
  await waiter('POST', `/sessions/${sessionId}/confirm`)

  // The drink is served while the food is still in the kitchen.
  for (const [name, seen] of [
    ['bar', ['served', 'preparing']],
    ['kitchen', ['served', 'served']],
  ] as const) {
    if (name === 'bar') {
      const [food] = (await station('GET', '/stations/kitchen/items')).items
      await station('POST', '/items/start', { item_ids: [food.id] })
    }
    const [item, ...others] = (await station('GET', `/stations/${name}/items`)).items
    expect(others).toEqual([])
    await station('POST', '/items/ready', { item_ids: [item.id] })
    const [delivery, ...rest] = (await waiter('GET', '/tasks')).tasks
    expect(rest).toEqual([])
    expect(delivery).toMatchObject({ kind: 'deliver', station: name, items: [{ id: item.id }] })
    await waiter('POST', `/tasks/${delivery.id}/claim`)
    await waiter('POST', `/tasks/${delivery.id}/complete`)
    expect(await customerSees()).toEqual(seen)
  }

  const [table] = (await waiter('GET', '/tables')).tables
  expect(table.session).toMatchObject({
    counts: { pending: 0, preparing: 0, ready: 0, served: 2 },
    total_cents: 920,
    waiting_tasks: 0,
  })
  expect(await waiter('POST', `/sessions/${sessionId}/close`)).toEqual({ status: 'closed' })

  const after = await call('GET', '/v1/session', customer)
  expect([after.status, after.body]).toEqual([410, { error: 'session_closed', review_url: null }])
  expect((await order(customer, [4])).status).toBe(410)
  expect((await waiter('GET', '/tables')).tables[0].session).toBeNull()
})
