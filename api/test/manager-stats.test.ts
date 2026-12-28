import { describe, expect, it } from 'vitest'
import { answer, ISO, refusal, useStaffApi } from './staff-support'
import { merchantId, tableId } from './support'

const { as, call, newMerchant, query, ready, seat, tasks, tokenOf } = useStaffApi()

const stats = async (search = '') =>
  call('GET', `/v1/manager/stats${search}`, tokenOf('manager'), undefined, merchantId(1))
const close = (sessionId: string, cancel: string[] = []) =>
  as('waiter', 'POST', `/sessions/${sessionId}/close`, { cancel_item_ids: cancel })
/** Moves a closed session in time. The times are those of Spain in winter. */
const moveTo = (id: string, times: { ordered: string; opened: string; served?: string; closed: string }) =>
  query(
    `with s as (update orders.table_sessions set created_at = $2, opened_at = $3, closed_at = $5 where id = $1),
       o as (update orders.orders set created_at = $2 where table_session_id = $1)
     update orders.service_tasks set finished_at = coalesce($4, finished_at)
     where table_session_id = $1 and kind = 'deliver'`,
    [id, times.ordered, times.opened, times.served ?? null, times.closed],
  )
const serve = async (...items: string[]) => {
  await ready(...items)
  for (const task of await tasks()) {
    if (task.kind !== 'deliver') continue
    await as('waiter', 'POST', `/tasks/${task.id}/claim`)
    await as('waiter', 'POST', `/tasks/${task.id}/complete`)
  }
}

describe('GET /v1/manager/stats', () => {
  it('is empty on a day with nothing', async () => {
    expect(answer(await stats('?day=2026-01-15'))).toEqual([
      200,
      {
        server_time: ISO,
        merchant_name: 'Bar La Gaviota Inventada',
        currency: 'EUR',
        day: '2026-01-15',
        tables: 0,
        rejected_tables: 0,
        sales_cents: 0,
        units: 0,
        cancelled_units: 0,
        confirm_seconds: null,
        kitchen_seconds: null,
        bar_seconds: null,
        hours: [],
        top_products: [],
        week_ago: { tables: 0, sales_cents: 0 },
        now: null,
      },
    ])
  })

  it('adds up what was closed that day, without what was cancelled or rejected', async () => {
    const { sessionId, itemIds } = await seat([4, 9])
    await serve(itemIds[0]!)
    await close(sessionId, [itemIds[1]!])
    const other = await seat([9], { table: 2 })
    await serve(...other.itemIds)
    await close(other.sessionId)
    const rejected = await seat([4], { table: 3, confirmed: false })
    await as('waiter', 'POST', `/sessions/${rejected.sessionId}/reject`)
    // One closes just before midnight in Spain, and the other just after it.
    await moveTo(sessionId, {
      ordered: '2026-01-15T21:10:00Z',
      opened: '2026-01-15T21:12:00Z',
      served: '2026-01-15T21:17:00Z',
      closed: '2026-01-15T22:59:59Z',
    })
    await moveTo(other.sessionId, {
      ordered: '2026-01-15T22:10:00Z',
      opened: '2026-01-15T22:11:00Z',
      served: '2026-01-15T22:21:00Z',
      closed: '2026-01-15T23:00:00Z',
    })
    await query('update orders.table_sessions set closed_at = $2 where id = $1', [
      rejected.sessionId,
      '2026-01-15T12:00:00Z',
    ])
    expect((await stats('?day=2026-01-15')).body).toMatchObject({
      tables: 1,
      rejected_tables: 1,
      sales_cents: 200,
      units: 1,
      cancelled_units: 1,
      confirm_seconds: 120,
      bar_seconds: 300,
      kitchen_seconds: null,
      hours: [{ hour: 22, sales_cents: 200 }],
      top_products: [{ name: 'Agua mineral 50 cl', quantity: 1, sales_cents: 200 }],
      now: null,
    })
    expect((await stats('?day=2026-01-16')).body).toMatchObject({
      tables: 1,
      sales_cents: 700,
      kitchen_seconds: 600,
      hours: [{ hour: 23, sales_cents: 700 }],
    })
    // Seven days later, both are what is compared with.
    expect((await stats('?day=2026-01-22')).body.week_ago).toEqual({ tables: 1, sales_cents: 200 })
    expect((await stats('?day=2026-01-23')).body.week_ago).toEqual({ tables: 1, sales_cents: 700 })
  })

  it('agrees with the history', async () => {
    for (const table of [1, 2]) {
      const { sessionId, itemIds } = await seat([4, 9], { table })
      await close(sessionId, [itemIds[1]!, itemIds[0]!].slice(table - 1))
    }
    const { body } = await stats()
    const page = await call(
      'GET',
      `/v1/manager/orders/history?day=${body.day}`,
      tokenOf('manager'),
      undefined,
      merchantId(1),
    )
    const total = page.body.sessions.reduce((sum: number, s: any) => sum + s.total_cents, 0)
    expect([body.tables, body.sales_cents]).toEqual([page.body.sessions.length, total])
  })

  it('says how things are now, apart from what is closed', async () => {
    await seat([4, 9])
    const pending = await seat([1], { table: 2, confirmed: false })
    await query(
      `update orders.service_tasks set created_at = now() - interval '121 seconds' where table_session_id = $1`,
      [pending.sessionId],
    )
    const { body } = await stats()
    expect(body).toMatchObject({ tables: 0, sales_cents: 0 })
    expect(body.now).toEqual({
      tables: 1,
      unconfirmed: 1,
      sales_cents: 900,
      on_shift: 1,
      late_tasks: 1,
    })
  })

  it('compares today with the same time a week ago', async () => {
    const add = (ago: string) =>
      query(
        `insert into orders.table_sessions (merchant_id, dining_table_id, status, created_at, opened_at, closed_at)
         select $1, $2, 'closed', t, t, t from (select
           ((now() at time zone 'Europe/Madrid') - $3::interval) at time zone 'Europe/Madrid' as t) x`,
        [merchantId(1), tableId(1), ago],
      )
    await add('7 days 1 second')
    await add('6 days 23 hours 59 minutes')
    // Within a second of midnight, the first one would be of another day.
    const [{ early }] = (await query(
      `select (now() at time zone 'Europe/Madrid')::time < '00:00:05' as early`,
    )) as [{ early: boolean }]
    if (!early) expect((await stats()).body.week_ago.tables).toBe(1)
  })

  it('knows nothing of other merchants, and is only for managers', async () => {
    const { sessionId, itemIds } = await seat([4])
    await close(sessionId, itemIds)
    const other = await newMerchant()
    const mine = await other.manager.call('GET', '/manager/stats')
    expect(mine.body).toMatchObject({ tables: 0, now: { tables: 0, on_shift: 0 } })
    const waiter = await other.hire('waiter')
    expect(answer(await waiter.call('GET', '/manager/stats'))).toEqual(refusal(403, 'forbidden'))
    for (const bad of ['?day=2026-02-30', '?day=0001-01-05', '?dia=1']) {
      expect(answer(await stats(bad))).toEqual(refusal(400, 'invalid_request'))
    }
  })
})
