import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest'
import { wait } from '../src/wait'
import { FakePushService, newPhone, newVapidKeys } from './push-support'
import { answer, merchantOf, refusal, staffId, useStaffApi, type Person } from './staff-support'
import { newToken } from './support'

vi.mock('../src/wait', () => ({ wait: vi.fn(async () => {}) }))

const api = useStaffApi()
const { as, call, env, newMerchant, pending, query, race, tokenOf } = api
const service = new FakePushService()
const keys = newVapidKeys()

const log = vi.spyOn(console, 'error').mockImplementation(() => {})
beforeAll(() => service.start())
beforeEach(async () => {
  Object.assign(env, { VAPID_PUBLIC_KEY: keys.publicKey, VAPID_PRIVATE_KEY: keys.privateKey })
  service.reset()
  log.mockClear()
  await query('delete from orders.staff_devices')
})
afterAll(() => {
  service.stop()
  log.mockRestore()
})

const devices = () =>
  query('select staff_member_id, merchant_id, endpoint, p256dh, auth from orders.staff_devices order by merchant_id')
const save = (who: Person, phone: object) => as(who, 'PUT', '/push', phone)
const row = (who: Person, phone: object) => ({
  staff_member_id: staffId(who),
  merchant_id: merchantOf(who),
  ...phone,
})

/** Somebody without an account, with their phone already in. */
async function hireWithCode() {
  const { id: merchant, manager } = await newMerchant()
  const id = crypto.randomUUID()
  await manager.call('POST', '/manager/staff', { id, name: 'Marta', role: 'waiter' })
  const enter = async () => {
    const { code } = (await manager.call('POST', `/manager/staff/${id}/access`)).body
    const key = `qr_${newToken()}`
    const res = await call('POST', '/v1/access/redeem', undefined, { code, key })
    expect(res.status).toBe(200)
    return key
  }
  const saveWith = (key: string, phone: object) =>
    call('PUT', '/v1/staff/push', key, phone, merchant)
  return { id, merchant, manager, enter, saveWith }
}

describe('the public key', () => {
  it('is given to waiters and managers, and is null without the two keys', async () => {
    expect(answer(await as('waiter', 'GET', '/push'))).toEqual([200, { public_key: keys.publicKey }])
    for (const missing of ['VAPID_PUBLIC_KEY', 'VAPID_PRIVATE_KEY']) {
      for (const value of ['', undefined]) {
        Object.assign(env, { VAPID_PUBLIC_KEY: 'x', VAPID_PRIVATE_KEY: 'x', [missing]: value })
        expect(answer(await as('manager', 'GET', '/push'))).toEqual([200, { public_key: null }])
      }
    }
  })

  it('is announced to whoever has a code, before they use it', async () => {
    const { manager } = await newMerchant()
    const id = crypto.randomUUID()
    await manager.call('POST', '/manager/staff', { id, name: 'Marta', role: 'waiter' })
    const { code } = (await manager.call('POST', `/manager/staff/${id}/access`)).body
    const lookUp = () => call('POST', '/v1/access/lookup', undefined, { code })
    expect((await lookUp()).body.has_alerts).toBe(true)
    env.VAPID_PRIVATE_KEY = ''
    expect((await lookUp()).body.has_alerts).toBe(false)
  })
})

describe('turning the alerts on', () => {
  it('saves the phone, and repeating it changes its keys', async () => {
    const phone = newPhone()
    expect(answer(await save('waiter', phone))).toEqual([204, undefined])
    expect(await devices()).toEqual([row('waiter', phone)])
    const renewed = { ...newPhone(), endpoint: phone.endpoint }
    expect((await save('waiter', renewed)).status).toBe(204)
    expect(await devices()).toEqual([row('waiter', renewed)])
  })

  it('refuses a malformed phone or an address that is not of a browser', async () => {
    const phone = newPhone()
    for (const wrong of [
      {},
      { ...phone, extra: 1 },
      { ...phone, endpoint: 'https://evil.example/x' },
      { ...phone, endpoint: phone.endpoint.replace('https', 'http') },
      { ...phone, endpoint: `${phone.endpoint} x` },
      { ...phone, endpoint: `${phone.endpoint}${'a'.repeat(2000)}` },
      { ...phone, p256dh: `${phone.p256dh}=` },
      // The right length, but not a point of the curve.
      { ...phone, p256dh: 'A'.repeat(87) },
      { ...phone, auth: phone.auth.slice(1) },
    ]) {
      expect(answer(await save('waiter', wrong))).toEqual(refusal(400, 'invalid_request'))
    }
    for (const path of ['/push/remove', '/push/test']) {
      const res = await as('waiter', 'POST', path, { endpoint: 'https://evil.example/x' })
      expect(answer(res)).toEqual(refusal(400, 'invalid_request'))
    }
    expect(await devices()).toEqual([])
  })

  it('is not for the tablet of a station', async () => {
    expect(answer(await save('station', newPhone()))).toEqual(refusal(403, 'forbidden'))
  })

  it('serves several merchants of one person', async () => {
    const phone = newPhone()
    await save('waiter2', phone)
    await save('otherManager', phone)
    expect(await devices()).toEqual([row('waiter2', phone), row('otherManager', phone)])
  })

  it('takes the phone from whoever used it before, at every merchant', async () => {
    const phone = newPhone()
    const kept = newPhone()
    await save('waiter2', phone)
    await save('otherManager', phone)
    await save('waiter2', kept)
    await save('waiter', phone)
    const left = await devices()
    expect(left).toHaveLength(2)
    expect(left).toEqual(expect.arrayContaining([row('waiter', phone), row('waiter2', kept)]))
  })
})

describe('the language of a phone', () => {
  const languages = async () =>
    (
      await query(
        'select merchant_id, language from orders.staff_devices order by merchant_id, language',
      )
    ).map((each) => [each.merchant_id, each.language])
  const [one, two] = [merchantOf('waiter2'), merchantOf('otherManager')]

  it('is Spanish unless the app says otherwise, and can be changed', async () => {
    const phone = newPhone()
    for (const [sent, saved] of [
      [{}, 'es'],
      [{ language: 'en' }, 'en'],
      [{ language: 'es' }, 'es'],
      [{ language: 'en' }, 'en'],
      // An app from before there was a choice.
      [{}, 'es'],
    ] as const) {
      expect(answer(await save('waiter', { ...phone, ...sent }))).toEqual([204, undefined])
      expect(await languages()).toEqual([[one, saved]])
    }
  })

  it('is one of the two', async () => {
    for (const language of ['fr', 'EN', 'en-GB', '', null, 1, ['en']]) {
      const res = await save('waiter', { ...newPhone(), language })
      expect(answer(res)).toEqual(refusal(400, 'invalid_request'))
    }
    expect(await devices()).toEqual([])
  })

  it('is that of whoever uses it now', async () => {
    const phone = newPhone()
    await save('waiter2', { ...phone, language: 'en' })
    await save('otherManager', { ...phone, language: 'en' })
    await save('waiter', phone)
    expect(await devices()).toEqual([row('waiter', phone)])
    expect(await languages()).toEqual([[one, 'es']])
  })

  it('changes at every merchant of the person, and only on that phone', async () => {
    const phone = newPhone()
    await save('waiter2', phone)
    await save('otherManager', phone)
    await save('waiter2', newPhone())
    await save('waiter', newPhone())
    await save('otherManager', { ...phone, language: 'en' })
    expect(await languages()).toEqual([[one, 'en'], [one, 'es'], [one, 'es'], [two, 'en']])
    expect(await devices()).toEqual(
      expect.arrayContaining([row('waiter2', phone), row('otherManager', phone)]),
    )
  })

  it('can be sent from two merchants at once', async () => {
    const phone = newPhone()
    await save('waiter2', phone)
    await save('otherManager', phone)
    for (let i = 0; i < 20; i++) {
      const language = i % 2 === 0 ? 'en' : 'es'
      const both = await Promise.all([
        save('waiter2', { ...phone, language }),
        save('otherManager', { ...phone, language }),
      ])
      expect(both.map(({ status }) => status)).toEqual([204, 204])
      expect(await languages()).toEqual([[one, language], [two, language]])
    }
  })
})

describe('losing access', () => {
  it('turns the alerts off when somebody is deactivated or leaves', async () => {
    const { manager, hire } = await newMerchant()
    for (const leave of [
      (person: any) => person.call('POST', '/staff/leave'),
      (person: any) =>
        manager.call('PUT', `/manager/staff/${person.staffId}`, { role: 'waiter', is_active: false }),
    ]) {
      const person = await hire('waiter')
      expect((await person.call('PUT', '/staff/push', newPhone())).status).toBe(204)
      expect(await devices()).toHaveLength(1)
      expect((await leave(person)).status).toBeLessThan(300)
      expect(await devices()).toEqual([])
    }
  })

  it('turns them off with a new code or on signing out', async () => {
    const { enter, saveWith } = await hireWithCode()
    const oldKey = await enter()
    expect((await saveWith(oldKey, newPhone())).status).toBe(204)
    expect(await devices()).toHaveLength(1)
    const key = await enter()
    expect(await devices()).toEqual([])
    expect(answer(await saveWith(oldKey, newPhone()))).toEqual(refusal(401, 'session_expired'))
    expect((await saveWith(key, newPhone())).status).toBe(204)
    expect((await call('POST', '/v1/auth/logout', key)).status).toBe(204)
    expect(await devices()).toEqual([])
  })

  it('also if it happens while the phone is being saved', async () => {
    const { id, manager, enter, saveWith } = await hireWithCode()
    const save = async () => saveWith(await key, newPhone())
    const renew = () => manager.call('POST', `/manager/staff/${id}/access`)
    let key = enter()
    await key
    const lock = { table: 'staff_members', id }
    const [created, late] = await race(lock, renew, save)
    expect([created.status, answer(late)]).toEqual([200, refusal(401, 'session_expired')])
    expect(await devices()).toEqual([])

    key = enter()
    await key
    const [saved, renewed] = await race(lock, save, renew)
    expect([saved.status, renewed.status]).toEqual([204, 200])
    expect(await devices()).toEqual([])
  })
})

describe('turning them off', () => {
  it('only removes the phone of whoever asks, at that merchant', async () => {
    const phone = newPhone()
    const remove = (who: Person) => as(who, 'POST', '/push/remove', { endpoint: phone.endpoint })
    await save('waiter2', phone)
    await save('otherManager', phone)
    expect((await remove('waiter')).status).toBe(204)
    expect(await devices()).toHaveLength(2)
    expect((await remove('waiter2')).status).toBe(204)
    expect((await remove('waiter2')).status).toBe(204)
    expect(await devices()).toEqual([row('otherManager', phone)])
  })
})

describe('the test alert', () => {
  const test = (who: Person, { endpoint }: { endpoint: string }) =>
    as(who, 'POST', '/push/test', { endpoint })

  it('reaches only the phone of whoever asks', async () => {
    const phone = newPhone()
    await save('waiter', phone)
    expect(answer(await test('manager', phone))).toEqual([200, { sent: false }])
    expect(service.received).toEqual([])
    expect(answer(await test('waiter', phone))).toEqual([200, { sent: true }])
    expect(service.received).toHaveLength(1)
    expect(service.received[0]!.notification).toEqual({
      title: 'Aviso de prueba',
      body: 'Los avisos llegan a este móvil · Bar La Gaviota Inventada',
      lang: 'es',
      dir: 'ltr',
      tag: 'test',
      renotify: true,
      navigate: 'http://localhost:8080/login',
      silent: false,
    })
  })

  it('is in the language of the phone', async () => {
    const phone = newPhone()
    await save('waiter', { ...phone, language: 'en' })
    expect(answer(await test('waiter', phone))).toEqual([200, { sent: true }])
    expect(service.received[0]!.notification).toMatchObject({
      title: 'Test alert',
      body: 'Alerts reach this phone · Bar La Gaviota Inventada',
      lang: 'en',
      tag: 'test',
    })
  })

  it('waits 5 seconds without a connection, and goes out even if the phone hangs up', async () => {
    const phone = newPhone()
    await save('waiter', phone)
    let lock = () => {}
    vi.mocked(wait).mockImplementationOnce(() => new Promise((resolve) => (lock = resolve)))
    vi.mocked(wait).mockClear()
    const response = test('waiter', phone)
    await expect.poll(() => vi.mocked(wait).mock.calls).toEqual([[5000]])
    const connections = async () =>
      (
        await query(`select count(*)::int as n from pg_stat_activity
          where datname = current_database() and pid <> pg_backend_pid()`)
      )[0].n
    await expect.poll(connections).toBe(0)
    expect(service.received).toEqual([])
    // Cloudflare stops what is left of a request that was dropped, except for this.
    const kept = pending.at(-1)!
    expect(await Promise.race([kept, Promise.resolve('not yet')])).toBe('not yet')
    lock()
    await kept
    expect(service.received).toHaveLength(1)
    expect(answer(await response)).toEqual([200, { sent: true }])
  })

  it('says when it could not be sent, and forgets a phone that is gone', async () => {
    const phone = newPhone()
    await save('waiter', phone)
    service.answers.set(phone.endpoint, () => new Response(null, { status: 500 }))
    expect(answer(await test('waiter', phone))).toEqual([200, { sent: false }])
    expect(await devices()).toHaveLength(1)
    service.answers.set(phone.endpoint, () => new Response(null, { status: 410 }))
    expect(answer(await test('waiter', phone))).toEqual([200, { sent: false }])
    expect(await devices()).toEqual([])
    expect(JSON.stringify(log.mock.calls)).not.toContain(phone.endpoint)

    await save('waiter', phone)
    env.VAPID_PRIVATE_KEY = ''
    expect(answer(await test('waiter', phone))).toEqual([200, { sent: false }])
  })

  it('has a limit for each phone', async () => {
    const seen: string[] = []
    env.SIGN_IN_LIMIT = {
      limit: async ({ key }) => ({ success: seen.push(key) <= 1 }),
    }
    const phone = newPhone()
    await save('waiter', phone)
    expect((await test('waiter', phone)).status).toBe(200)
    expect(answer(await test('waiter', phone))).toEqual(refusal(429, 'too_many_requests'))
    expect(service.received).toHaveLength(1)
    expect(seen[0]).toBe(seen[1])
    expect(seen[0]).not.toContain(phone.endpoint)
    delete env.SIGN_IN_LIMIT
  })
})

it('needs a session, as every other route', async () => {
  const res = await call('PUT', '/v1/staff/push', undefined, newPhone(), merchantOf('waiter'))
  expect(answer(res)).toEqual(refusal(401, 'session_expired'))
  const other = await call('PUT', '/v1/staff/push', tokenOf('waiter'), newPhone(), merchantOf('otherWaiter'))
  expect(answer(other)).toEqual(refusal(403, 'not_staff'))
})
