import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest'
import { withDb } from '../src/db/client'
import { claimDueAlerts, readNextAlert, sendMissedAlerts } from '../src/push/alerts'
import { runAlarm, wake, type AlarmStorage } from '../src/push/schedule'
import { FakePushService, newPhone, newVapidKeys } from './push-support'
import { merchantOf, staffId, useStaffApi, type Person } from './staff-support'
import { merchantId } from './support'

const api = useStaffApi()
const { as, context, call, connect, env, expectConsistent, onShift, order, query, ready, seat, tasks } = api
const service = new FakePushService()
const vapid = newVapidKeys()

const VENUE = 'Bar La Gaviota Inventada'

/** The storage of an object, with the alarm that Cloudflare would run. */
class FakeStorage {
  readonly saved = new Map<string, unknown>()
  alarm: number | null = null
  writes = 0
  get = async (key: string) => this.saved.get(key)
  put = async (key: string, value: unknown) => void (this.writes++, this.saved.set(key, value))
  getAlarm = async () => this.alarm
  setAlarm = async (at: number) => void (this.writes++, (this.alarm = at))
}
let objects = new Map<string, FakeStorage>()
/** How many times an object has been told about a task. */
let told = 0

const storageOf = (merchant = merchantId(1)) => objects.get(merchant)
/** Runs the alarm of a merchant, as Cloudflare does: it is no longer set when it starts. */
const ring = async (merchant = merchantId(1)) => {
  const storage = storageOf(merchant)!
  storage.alarm = null
  await runAlarm({ ...context(), storage: storage as unknown as AlarmStorage })
}
const cron = () => sendMissedAlerts(context())

const log = vi.spyOn(console, 'error').mockImplementation(() => {})
beforeAll(() => service.start())
beforeEach(async () => {
  objects = new Map()
  told = 0
  service.reset()
  log.mockClear()
  Object.assign(env, {
    VAPID_PUBLIC_KEY: vapid.publicKey,
    VAPID_PRIVATE_KEY: vapid.privateKey,
    ALERTS: {
      getByName: (name: string) => ({
        taskOpened: (merchant: string) => {
          told++
          if (!objects.has(name)) objects.set(name, new FakeStorage())
          return wake(objects.get(name) as unknown as AlarmStorage, merchant)
        },
      }),
    },
  })
  await query('delete from orders.staff_devices')
  await query('update orders.staff_members set on_shift_since = null where id <> $1', [staffId('waiter')])
})
afterAll(() => {
  service.stop()
  log.mockRestore()
})

const enable = async (...people: Person[]) => {
  const phones: Partial<Record<Person, string>> = {}
  for (const who of people) {
    const phone = newPhone()
    expect((await as(who, 'PUT', '/push', phone)).status).toBe(204)
    phones[who] = phone.endpoint
  }
  return phones as Record<Person, string>
}
/** Makes it as if this many seconds had gone by. */
const pass = (seconds: number) =>
  query(
    `update orders.service_tasks set open_since = open_since - $1 * interval '1 second',
      created_at = created_at - $1 * interval '1 second' where status = 'open'`,
    [seconds],
  )
/** The second merchant has a task too. */
const openTaskOfOther = () =>
  query(
    `with s as (insert into orders.table_sessions (merchant_id, dining_table_id)
       select merchant_id, id from orders.dining_tables where merchant_id = $1 limit 1
       returning id, merchant_id)
     insert into orders.service_tasks (merchant_id, table_session_id, kind)
     select merchant_id, id, 'confirm_session' from s`,
    [merchantId(2)],
  )
const take = () => {
  const { received } = service
  service.received = []
  return received
}
const texts = () => take().map(({ notification: { title, body } }) => `${title}: ${body}`)
const secondsTo = (storage?: FakeStorage) => (storage!.alarm! - Date.now()) / 1000

describe('the moment a task opens', () => {
  it('the object of the merchant is told, and only then', async () => {
    const { customer, itemIds } = await seat([1, 9])
    expect(told).toBe(1)
    // More orders of the same table do not ask for anything.
    await order(customer, [1])
    expect(told).toBe(1)
    await as('station', 'POST', '/items/start', { item_ids: itemIds })
    expect(told).toBe(1)
    await ready(itemIds[0]!)
    expect(told).toBe(2)

    const [task] = await tasks()
    await as('waiter', 'POST', `/tasks/${task.id}/claim`)
    expect(told).toBe(2)
    await as('waiter', 'POST', `/tasks/${task.id}/release`)
    expect(told).toBe(3)

    const bill = (payment_method: string) =>
      call('POST', '/v1/session/bill', customer, { payment_method })
    expect((await bill('card')).status).toBe(200)
    expect(told).toBe(4)
    expect((await bill('cash')).status).toBe(200)
    expect(told).toBe(4)

    await as('waiter', 'PUT', '/shift', { on_shift: false })
    expect(told).toBe(5)
    await onShift('waiter')
    const change = { role: 'station', is_active: true }
    await call('PUT', `/v1/manager/staff/${staffId('waiter2')}`, api.tokenOf('manager'), change, merchantId(1))
    expect(told).toBe(6)
    await query(`update orders.staff_members set role = 'waiter' where id = $1`, [staffId('waiter2')])
    expect([...objects.keys()]).toEqual([merchantId(1)])
    expect(storageOf()!.saved.get('merchant_id')).toBe(merchantId(1))
  })

  it.each<[string, () => unknown]>([
    ['fails', () => Promise.reject(new Error('object down'))],
    ['is slow', () => new Promise((done) => setTimeout(done, 3000))],
    ['cannot be reached', () => { throw new Error('no object') }],
  ])('an order is saved the same if the object %s', async (_name, taskOpened) => {
    env.ALERTS = { getByName: () => ({ taskOpened }) } as unknown as Env['ALERTS']
    const started = Date.now()
    await seat([1], { confirmed: false })
    expect(Date.now() - started).toBeLessThan(2500)
    expect(await tasks()).toHaveLength(1)
  })

  it('nothing happens without the keys', async () => {
    await enable('waiter')
    env.VAPID_PRIVATE_KEY = undefined
    await seat([1], { confirmed: false })
    await cron()
    expect([told, service.received.length]).toEqual([0, 0])
    expect((await query('select notify_count from orders.service_tasks'))[0].notify_count).toBe(0)
  })
})

describe('who gets each alert', () => {
  it('those on shift, and from 2 minutes on, every manager', async () => {
    const phones = await enable('waiter', 'waiter2', 'manager', 'otherWaiter', 'otherManager')
    // The other merchant has people on shift too.
    await query(`update orders.staff_members set on_shift_since = now() where merchant_id = $1`, [merchantId(2)])
    await seat([1], { confirmed: false })
    const reached = async () => {
      await ring()
      return take().map(({ endpoint }) => endpoint).sort()
    }
    expect(await reached()).toEqual([phones.waiter])
    await pass(30)
    expect(await reached()).toEqual([phones.waiter])
    await pass(30)
    await onShift('waiter2')
    expect(await reached()).toEqual([phones.waiter, phones.waiter2].sort())
    await pass(60)
    expect(await reached()).toEqual([phones.waiter, phones.waiter2, phones.manager].sort())
    await as('waiter', 'PUT', '/shift', { on_shift: false })
    await pass(120)
    expect(await reached()).toEqual([phones.waiter2, phones.manager].sort())
    await query('update orders.staff_members set on_shift_since = null')
    await pass(120)
    expect(await reached()).toEqual([phones.manager])
    // Turned into a tablet of a station: the phone stays, without alerts.
    await query(`update orders.staff_members set role = 'station' where id = $1`, [staffId('manager')])
    await pass(120)
    expect(await reached()).toEqual([])
    await query(`update orders.staff_members set role = 'manager' where id = $1`, [staffId('manager')])
  })

  it('says the table, what to do and, when it repeats, how long it has been', async () => {
    await enable('waiter')
    const { customer, itemIds } = await seat([1, 9], { confirmed: false })
    const [{ id }] = await tasks()
    await ring()
    const [{ headers, notification }] = take() as [any]
    expect(notification).toMatchObject({
      title: 'Terraza 1',
      body: `Confirmar mesa · ${VENUE}`,
      tag: id,
      navigate: 'http://localhost:8080/login',
    })
    expect(headers.get('Topic')).toMatch(/^[\da-f]{32}$/)
    await pass(35)
    await ring()
    expect(texts()).toEqual([`Terraza 1: Confirmar mesa · espera 30 s · ${VENUE}`])
    await pass(90)
    await ring()
    expect(texts()).toEqual([`Terraza 1: Confirmar mesa · espera 2 min · ${VENUE}`])

    const [task] = await tasks()
    await as('waiter', 'POST', `/sessions/${task.session_id}/confirm`)
    await ready(...itemIds)
    await call('POST', '/v1/session/bill', customer, { payment_method: 'card' })
    await ring()
    expect(texts().sort()).toEqual([
      `Terraza 1: Llevar de barra · ${VENUE}`,
      `Terraza 1: Llevar de cocina · ${VENUE}`,
      `Terraza 1: Piden la cuenta · ${VENUE}`,
    ])
  })

  it('is in the language of each phone', async () => {
    const phones = await enable('waiter', 'waiter2')
    await onShift('waiter2')
    const english = { ...newPhone(), language: 'en' }
    expect((await as('waiter2', 'PUT', '/push', english)).status).toBe(204)
    /** What each phone has received, sorted. */
    const received = () => {
      const all = take()
      return [phones.waiter, phones.waiter2, english.endpoint].map((endpoint) =>
        all
          .filter((each) => each.endpoint === endpoint)
          .map(({ notification: { title, body, lang } }) => `${lang} ${title}: ${body}`)
          .sort(),
      )
    }
    const both = (spanish: string[], translated: string[]) => {
      const es = spanish.map((text) => `es Terraza 1: ${text} · ${VENUE}`)
      return [es, es, translated.map((text) => `en Terraza 1: ${text} · ${VENUE}`)]
    }

    const { customer, itemIds } = await seat([1, 9], { confirmed: false })
    await ring()
    expect(received()).toEqual(both(['Confirmar mesa'], ['Table to confirm']))
    await pass(35)
    await ring()
    expect(received()).toEqual(
      both(['Confirmar mesa · espera 30 s'], ['Table to confirm · waiting 30 s']),
    )
    await pass(90)
    // The cron does the same.
    await cron()
    expect(received()).toEqual(
      both(['Confirmar mesa · espera 2 min'], ['Table to confirm · waiting 2 min']),
    )

    const [task] = await tasks()
    await as('waiter', 'POST', `/sessions/${task.session_id}/confirm`)
    await ready(...itemIds)
    await call('POST', '/v1/session/bill', customer, { payment_method: 'card' })
    await ring()
    expect(received()).toEqual(
      both(
        ['Llevar de barra', 'Llevar de cocina', 'Piden la cuenta'],
        ['Bill requested', 'Pick up from the bar', 'Pick up from the kitchen'],
      ),
    )
  })

  it('names the merchant of each alert, and shortens a name that is too long', async () => {
    const phones = await enable('waiter', 'otherWaiter')
    const english = { ...newPhone(), language: 'en' }
    await as('waiter', 'PUT', '/push', english)
    await query('update orders.staff_members set on_shift_since = now() where id = $1', [
      staffId('otherWaiter'),
    ])
    const [{ name }] = (await query('select name from orders.merchants where id = $1', [merchantId(2)])) as [any]
    // The API does not accept it, but nothing stops it in the database.
    await query('update orders.merchants set name = $2 where id = $1', [merchantId(1), '🍤'.repeat(5000)])
    try {
      await seat([1], { confirmed: false })
      await openTaskOfOther()
      await cron()
    } finally {
      await query('update orders.merchants set name = $2 where id = $1', [merchantId(1), VENUE])
    }
    const bodies = new Map(take().map((each) => [each.endpoint, each.notification.body]))
    expect(bodies.get(phones.waiter)).toBe(`Confirmar mesa · ${'🍤'.repeat(79)}…`)
    expect(bodies.get(english.endpoint)).toBe(`Table to confirm · ${'🍤'.repeat(79)}…`)
    expect(bodies.get(phones.otherWaiter)).toBe(`Confirmar mesa · ${name}`)
  })
})

describe('the schedule', () => {
  it('is 0, 30 s, 60 s, 2 min and every 2 min until half an hour', async () => {
    await enable('waiter')
    await seat([1], { confirmed: false })
    const at: number[] = []
    for (;;) {
      await ring()
      expect(take()).toHaveLength(1)
      const [{ age }] = (await query(
        'select extract(epoch from now() - open_since)::int as age from orders.service_tasks',
      )) as [any]
      // The seconds that the test itself takes do not count.
      at.push(Math.floor(age / 10) * 10)
      const { alarm } = storageOf()!
      if (alarm === null) break
      await pass((alarm - Date.now()) / 1000)
    }
    const minutes = Array.from({ length: 14 }, (_, n) => (n + 1) * 120)
    expect(at).toEqual([0, 30, 60, ...minutes])
    await pass(120)
    await cron()
    expect(take()).toEqual([])
    // It is still there for whoever opens the app.
    expect(await tasks()).toHaveLength(1)
  }, 20_000)

  it('makes one alert of those that were missed', async () => {
    await enable('waiter')
    await seat([1], { confirmed: false })
    await pass(5 * 60)
    await cron()
    expect(texts()).toEqual([`Terraza 1: Confirmar mesa · espera 5 min · ${VENUE}`])
    await cron()
    expect(take()).toEqual([])
  })

  it.each(['claim', 'confirm', 'reject'])('stops when somebody does this: %s', async (action) => {
    await enable('waiter')
    const { sessionId } = await seat([1], { confirmed: false })
    await ring()
    take()
    const [{ id }] = await tasks()
    const path = action === 'claim' ? `/tasks/${id}/claim` : `/sessions/${sessionId}/${action}`
    expect((await as('waiter', 'POST', path)).status).toBe(200)
    await query(`update orders.service_tasks set open_since = open_since - interval '1 minute'`)
    await ring()
    await cron()
    expect(take()).toEqual([])
    expect(storageOf()!.alarm).toBeNull()
  })

  it('starts again when somebody releases it, and keeps the time of the customer', async () => {
    await enable('waiter')
    await seat([1], { confirmed: false })
    await pass(10 * 60)
    await ring()
    const [{ id, created_at }] = await tasks()
    await as('waiter', 'POST', `/tasks/${id}/claim`)
    await as('waiter', 'POST', `/tasks/${id}/release`)
    take()
    await ring()
    expect(texts()).toEqual([`Terraza 1: Confirmar mesa · ${VENUE}`])
    expect(secondsTo(storageOf())).toBeGreaterThan(25)
    expect(secondsTo(storageOf())).toBeLessThanOrEqual(30.1)
    expect((await tasks())[0].created_at).toBe(created_at)
    await pass(30)
    await ring()
    expect(texts()).toEqual([`Terraza 1: Confirmar mesa · espera 10 min · ${VENUE}`])
  })

  it('starts again when a released delivery joins another, or a dish joins one', async () => {
    await enable('waiter')
    const { itemIds } = await seat([1, 4, 1])
    await ready(itemIds[0]!)
    const [first] = await tasks()
    await as('waiter', 'POST', `/tasks/${first.id}/claim`)
    await ready(itemIds[1]!)
    await pass(40 * 60)
    await ring()
    expect(take()).toEqual([])
    await as('waiter', 'POST', `/tasks/${first.id}/release`)
    await ring()
    expect(texts()).toEqual([`Terraza 1: Llevar de barra · ${VENUE}`])

    await pass(40 * 60)
    // Marking the same again is not a new dish.
    await ready(itemIds[1]!)
    await ring()
    expect(take()).toEqual([])
    await ready(itemIds[2]!)
    await ring()
    expect(texts()).toEqual([`Terraza 1: Llevar de barra · ${VENUE}`])
    expect(await tasks()).toHaveLength(1)
    await expectConsistent()
  })
})

describe('the object', () => {
  it('sets no alarm if nobody has a phone, and the cron finds the first one', async () => {
    await seat([1], { confirmed: false })
    await ring()
    expect(storageOf()!.alarm).toBeNull()
    await enable('waiter')
    await cron()
    expect(take()).toHaveLength(1)
    // It has told the object, which goes on at the exact times.
    expect(storageOf()!.alarm).not.toBeNull()
    await ring()
    expect(take()).toEqual([])
    expect(secondsTo(storageOf())).toBeGreaterThan(20)
  })

  it('keeps an earlier alarm that was set while it worked', async () => {
    await enable('waiter')
    await seat([1], { confirmed: false })
    const storage = storageOf()!
    const soon = Date.now()
    storage.alarm = soon
    await runAlarm({ ...context(), storage: storage as unknown as AlarmStorage })
    expect(storage.alarm).toBe(soon)
  })

  it('does not hurry for a task that is locked, and sends it afterwards', async () => {
    await enable('waiter')
    await seat([1], { confirmed: false })
    const other = await connect()
    try {
      await other.query('begin')
      await other.query('select 1 from orders.service_tasks for update')
      await ring()
      expect(take()).toEqual([])
      expect(secondsTo(storageOf())).toBeGreaterThan(0.8)
      await other.query('commit')
    } finally {
      await other.end()
    }
    await ring()
    expect(take()).toHaveLength(1)
  })

  it('fails without a database, for Cloudflare to run it again', async () => {
    await enable('waiter')
    await seat([1], { confirmed: false })
    env.HYPERDRIVE = { connectionString: 'postgresql://x:x@127.0.0.1:1/x' } as Hyperdrive
    await expect(ring()).rejects.toThrow('try_again')
    await expect(cron()).rejects.toThrow('try_again')
    delete env.HYPERDRIVE
    await ring()
    expect(take()).toHaveLength(1)
  })
})

describe('several senders', () => {
  it('never send the same alert twice', async () => {
    await enable('waiter')
    for (const table of [1, 2, 3]) await seat([1], { table, confirmed: false })
    for (const wait of [0, 30, 30, 60, 120]) {
      await pass(wait)
      await Promise.all([ring(), cron(), ring(), cron()])
      expect(texts().sort()).toHaveLength(3)
    }
  })

  it('share out what does not fit in one run, and one phone does not stop the others', async () => {
    await enable('waiter')
    // Eleven phones in all: only one alert fits.
    for (let i = 0; i < 10; i++) {
      const { endpoint, p256dh, auth } = newPhone()
      await query(
        `insert into orders.staff_devices (merchant_id, staff_member_id, endpoint, p256dh, auth)
         values ($1, $2, $3, $4, $5)`,
        [merchantId(1), staffId('waiter'), endpoint, p256dh, auth],
      )
      if (i === 0) service.answers.set(endpoint, () => Promise.reject(new TypeError('down')))
    }
    for (const table of [1, 2]) await seat([1], { table, confirmed: false })
    await ring()
    expect(new Set(texts())).toEqual(new Set([`Terraza 1: Confirmar mesa · ${VENUE}`]))
    expect(secondsTo(storageOf())).toBeLessThan(1.1)
    await ring()
    expect(texts()).toHaveLength(11)
    expect(secondsTo(storageOf())).toBeGreaterThan(20)
  })

  it('the cron serves every merchant', async () => {
    const phones = await enable('waiter', 'otherWaiter')
    await query('update orders.staff_members set on_shift_since = now() where id = $1', [staffId('otherWaiter')])
    await seat([1], { confirmed: false })
    await withDb(context(), async (db) => {
      expect(await claimDueAlerts(db, merchantOf('otherWaiter'))).toEqual([])
      expect(await readNextAlert(db, merchantOf('otherWaiter'))).toBeNull()
    })
    await openTaskOfOther()
    await cron()
    expect(take().map(({ endpoint }) => endpoint).sort()).toEqual(
      [phones.waiter, phones.otherWaiter].sort(),
    )
    expect(objects.size).toBe(2)
  })
})

describe('the push service', () => {
  it('makes us forget a phone that is gone, at every merchant', async () => {
    const phone = newPhone()
    await as('waiter2', 'PUT', '/push', phone)
    await as('otherManager', 'PUT', '/push', phone)
    const { waiter } = await enable('waiter')
    await onShift('waiter2')
    service.answers.set(phone.endpoint, () => new Response(null, { status: 410 }))
    await seat([1], { confirmed: false })
    await ring()
    expect(take()).toHaveLength(2)
    expect((await query('select endpoint from orders.staff_devices')).map((d) => d.endpoint)).toEqual([waiter])
  })

  it('does not change anything when it fails, and is not told on in the logs', async () => {
    const { waiter } = await enable('waiter')
    service.answers.set(waiter, () => new Response(null, { status: 500 }))
    await seat([1], { confirmed: false })
    await ring()
    expect(take()).toHaveLength(1)
    expect(await tasks()).toHaveLength(1)
    expect(secondsTo(storageOf())).toBeGreaterThan(20)
    const logged = JSON.stringify(log.mock.calls)
    expect(logged).toContain('Alerts not delivered: 1 of 1')
    expect(logged).not.toContain(waiter)
    expect(logged).not.toContain('Terraza')
  })

  it('is not reached with keys that are wrong', async () => {
    await enable('waiter')
    // Others, because the signature of the right ones is kept.
    Object.assign(env, { VAPID_PUBLIC_KEY: newVapidKeys().publicKey, VAPID_PRIVATE_KEY: 'wrong' })
    await seat([1], { confirmed: false })
    await ring()
    expect(take()).toEqual([])
    expect(JSON.stringify(log.mock.calls)).toContain('Alerts not sent')
  })
})
