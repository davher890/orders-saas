import { describe, expect, it } from 'vitest'
import { answer, refusal, useStaffApi } from './staff-support'
import { newToken, qr } from './support'

const { call, query, as, seat, order, onShift } = useStaffApi()

const ask = (token: string, payment_method: unknown = 'card') =>
  call('POST', '/v1/session/bill', token, { payment_method })
const bills = async () =>
  (await as('waiter', 'GET', '/tasks')).body.tasks.filter((task: any) => task.kind === 'bill')
const sessionRow = async (id: string) =>
  (await query('select status, payment_method from orders.table_sessions where id = $1', [id]))[0]

describe('POST /v1/session/bill', () => {
  it('tells staff how they pay and how much', async () => {
    const { customer, sessionId } = await seat([4, 9])
    const res = await ask(customer)
    expect(res.status).toBe(200)
    expect(res.body.session).toMatchObject({ status: 'bill_requested', payment_method: 'card' })
    expect(await bills()).toMatchObject([
      { session_id: sessionId, status: 'open', payment_method: 'card', total_cents: 900, items: [] },
    ])
    const { tables } = (await as('waiter', 'GET', '/tables')).body
    expect(tables.find((table: any) => table.session?.id === sessionId).session).toMatchObject({
      status: 'bill_requested',
      payment_method: 'card',
    })
    expect((await as('waiter', 'GET', `/sessions/${sessionId}`)).body.session).toMatchObject({
      status: 'bill_requested',
      payment_method: 'card',
    })
  })

  it('leaves one alert however many times and phones ask, with the last way to pay', async () => {
    const { customer } = await seat([4])
    const guest = newToken()
    await call('POST', `/v1/t/${qr(1)}/join`, guest)
    const all = await Promise.all([ask(customer), ask(guest), ask(customer), ask(guest)])
    expect(all.map((res) => res.status)).toEqual([200, 200, 200, 200])
    expect((await ask(guest, 'cash')).body.session.payment_method).toBe('cash')
    expect(await bills()).toMatchObject([{ payment_method: 'cash' }])
    expect(await query(`select 1 from orders.service_tasks where kind = 'bill'`)).toHaveLength(1)
  })

  it('is refused before the table is confirmed, once closed and with other data', async () => {
    const { customer, sessionId, itemIds } = await seat([4], { confirmed: false })
    expect(answer(await ask(customer))).toEqual(refusal(409, 'not_confirmed'))
    await as('waiter', 'POST', `/sessions/${sessionId}/confirm`)
    expect(answer(await ask(customer, 'bitcoin'))).toEqual(refusal(400, 'invalid_request'))
    expect(answer(await ask(newToken()))).toEqual(refusal(404, 'session_not_found'))
    await as('waiter', 'POST', `/sessions/${sessionId}/close`, { cancel_item_ids: itemIds })
    expect(answer(await ask(customer))).toEqual(refusal(410, 'session_closed'))
    expect(await query(`select 1 from orders.service_tasks where kind = 'bill'`)).toHaveLength(0)
  })

  it('is withdrawn by a new order, even if somebody had claimed it, and can be asked again', async () => {
    const { customer, sessionId } = await seat([4])
    await ask(customer)
    const [task] = await bills()
    expect((await as('waiter', 'POST', `/tasks/${task.id}/claim`)).body).toMatchObject({
      payment_method: 'card',
      total_cents: 200,
    })
    const res = await order(customer, [9])
    expect(res.body.view.session).toMatchObject({ status: 'open', payment_method: null })
    expect(await bills()).toEqual([])
    expect(await sessionRow(sessionId)).toEqual({ status: 'open', payment_method: null })
    await ask(customer, 'cash')
    expect(await bills()).toMatchObject([{ total_cents: 900, payment_method: 'cash' }])
  })

  it('does not withdraw it when an earlier order is sent again', async () => {
    const { customer, sessionId } = await seat([4])
    const [row] = await query('select client_request_id from orders.orders')
    await ask(customer)
    const retry = await call('POST', `/v1/t/${qr(1)}/orders`, customer, {
      client_request_id: row!.client_request_id,
      expected_total_cents: 0,
      items: [{ product_id: row!.client_request_id, quantity: 1 }],
    })
    expect(retry.status).toBe(200)
    expect((await sessionRow(sessionId))!.status).toBe('bill_requested')
  })
})

describe('the alert of a bill', () => {
  it('is finished by closing the table, and not by completing it', async () => {
    const { customer, sessionId, itemIds } = await seat([4])
    await ask(customer)
    const [task] = await bills()
    await as('waiter', 'POST', `/tasks/${task.id}/claim`)
    expect(answer(await as('waiter', 'POST', `/tasks/${task.id}/complete`))).toEqual(
      refusal(409, 'wrong_kind'),
    )
    await as('waiter', 'POST', `/sessions/${sessionId}/close`, { cancel_item_ids: itemIds })
    expect(await query('select status from orders.service_tasks where id = $1', [task.id])).toEqual([
      { status: 'done' },
    ])
    expect(await sessionRow(sessionId)).toEqual({ status: 'closed', payment_method: 'card' })
  })

  it('is free again when released or when the shift ends', async () => {
    await onShift('waiter2')
    const { customer } = await seat([4])
    await ask(customer)
    const [task] = await bills()
    await as('waiter', 'POST', `/tasks/${task.id}/claim`)
    await as('waiter', 'POST', `/tasks/${task.id}/release`)
    expect(await bills()).toMatchObject([{ id: task.id, status: 'open' }])
    await as('waiter', 'POST', `/tasks/${task.id}/claim`)
    await as('waiter', 'PUT', '/shift', { on_shift: false })
    const { tasks } = (await as('waiter2', 'GET', '/tasks')).body
    expect(tasks).toMatchObject([{ id: task.id, status: 'open' }])
  })
})
