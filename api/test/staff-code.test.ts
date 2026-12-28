import { createHash, randomBytes, randomUUID } from 'node:crypto'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { answer, ISO, refusal, useStaffApi } from './staff-support'

const { call, expectConsistent, newMerchant, newPerson, query, race } = useStaffApi()
afterEach(expectConsistent)

type Bar = Awaited<ReturnType<typeof newMerchant>>
const newKey = () => `qr_${randomBytes(32).toString('base64url')}`
const hash = (text: string) => createHash('sha256').update(text).digest('hex')
const add = async (bar: Bar, name = 'Marta', role = 'waiter') => {
  const id = randomUUID()
  const res = await bar.manager.call('POST', '/manager/staff', { id, name, role })
  expect(res.status).toBe(200)
  return id
}
const newCode = (bar: Bar, id: string) => bar.manager.call('POST', `/manager/staff/${id}/access`)
const lookUp = (code: unknown) => call('POST', '/v1/access/lookup', undefined, { code })
const redeem = (code: unknown, key: unknown = newKey()) =>
  call('POST', '/v1/access/redeem', undefined, { code, key })
const change = (bar: Bar, id: string, role: string, is_active = true) =>
  bar.manager.call('PUT', `/manager/staff/${id}`, { role, is_active })
const me = (bar: Bar, key: string) => call('GET', '/v1/staff/me', key, undefined, bar.id)
const accessOf = async (bar: Bar, id: string) =>
  (await bar.manager.call('GET', '/manager/staff')).body.staff.find((each: any) => each.id === id)
    .access
/** Somebody who is already in with their phone. */
const enter = async (bar: Bar, name?: string, role?: string) => {
  const id = await add(bar, name, role)
  const { code } = (await newCode(bar, id)).body
  const key = newKey()
  expect((await redeem(code, key)).status).toBe(200)
  return { id, code: code as string, key }
}

const NOT_FOUND = refusal(404, 'access_not_found')
const INVALID = refusal(400, 'invalid_request')
const EXPIRED = refusal(401, 'session_expired')

describe('somebody without an account', () => {
  it('gets in with a code, and works like anybody else', async () => {
    const bar = await newMerchant('Bar Uno')
    const id = await add(bar)
    expect(await accessOf(bar, id)).toBe('none')
    const created = await newCode(bar, id)
    expect(answer(created)).toEqual([
      200,
      { code: expect.stringMatching(/^[\w-]{43}$/), expires_at: ISO },
    ])
    const hours = (Date.parse(created.body.expires_at) - Date.now()) / 3_600_000
    expect(hours).toBeGreaterThan(23.9)
    expect(hours).toBeLessThan(24.1)
    expect(await accessOf(bar, id)).toBe('pending')
    expect(answer(await lookUp(created.body.code))).toEqual([
      200,
      { merchant_name: 'Bar Uno', name: 'Marta', role: 'waiter', has_alerts: false },
    ])

    const account = { name: 'Marta', merchants: [{ id: bar.id, name: 'Bar Uno', role: 'waiter' }] }
    const key = newKey()
    // The second one is a retry.
    for (let i = 0; i < 2; i++) {
      const res = await redeem(created.body.code, key)
      expect(answer(res)).toEqual([200, { account }])
      expect(res.headers.get('Cache-Control')).toBe('no-store')
    }
    expect(await accessOf(bar, id)).toBe('active')
    expect(answer(await call('GET', '/v1/account', key))).toEqual([200, account])
    expect((await me(bar, key)).body).toMatchObject({ id, name: 'Marta', role: 'waiter' })
    const shift = await call('PUT', '/v1/staff/shift', key, { on_shift: true }, bar.id)
    expect(shift.status).toBe(200)
  })

  it('is added once, however many times it is sent', async () => {
    const bar = await newMerchant()
    const body = { id: randomUUID(), name: 'Marta', role: 'station' }
    const first = await bar.manager.call('POST', '/manager/staff', body)
    expect(answer(await bar.manager.call('POST', '/manager/staff', body))).toEqual(answer(first))
    const CONFLICT = refusal(409, 'request_conflict')
    const other = await newMerchant()
    expect(answer(await other.manager.call('POST', '/manager/staff', body))).toEqual(CONFLICT)
    const taken = { ...body, id: bar.manager.staffId }
    expect(answer(await bar.manager.call('POST', '/manager/staff', taken))).toEqual(CONFLICT)
    for (const wrong of [{ role: 'manager' }, { name: ' ' }, { id: 'x' }, { email: 'a@b.c' }]) {
      const res = await bar.manager.call('POST', '/manager/staff', { ...body, ...wrong })
      expect(answer(res)).toEqual(INVALID)
    }
  })

  it('cannot become a manager', async () => {
    const bar = await newMerchant()
    const { id, key } = await enter(bar)
    expect(answer(await change(bar, id, 'manager'))).toEqual(refusal(409, 'account_required'))
    expect((await change(bar, id, 'station')).status).toBe(200)
    expect((await me(bar, key)).body.role).toBe('station')
    const res = await call('GET', '/v1/manager/staff', key, undefined, bar.id)
    expect(answer(res)).toEqual(refusal(403, 'forbidden'))
  })

  it('only gets to the merchant that gave the code, and has no account', async () => {
    const [bar, other] = [await newMerchant(), await newMerchant()]
    const { key } = await enter(bar)
    expect(answer(await me(other, key))).toEqual(refusal(403, 'not_staff'))
    for (const [method, path, body] of [
      ['PUT', '/account', { name: 'Otra' }],
      ['POST', '/account/merchants', { id: randomUUID(), name: 'Bar' }],
      ['POST', '/invitations/accept', { token: 'x' }],
    ] as const) {
      const res = await call(method, `/v1${path}`, key, body)
      expect(answer(res)).toEqual(refusal(403, 'account_required'))
    }
  })
})

describe('a phone is left out', () => {
  it.each<[string, (bar: Bar, id: string, key: string) => Promise<{ status: number }>]>([
    ['another code is made', (bar, id) => newCode(bar, id)],
    ['the person is deactivated', (bar, id) => change(bar, id, 'waiter', false)],
    ['they leave', (bar, _id, key) => call('POST', '/v1/staff/leave', key, undefined, bar.id)],
    ['they sign out', (_bar, _id, key) => call('POST', '/v1/auth/logout', key)],
  ])('when %s', async (_name, stop) => {
    const bar = await newMerchant()
    const { id, code, key } = await enter(bar)
    const bystander = await enter(bar, 'Luis')
    expect((await stop(bar, id, key)).status).toBeLessThan(300)
    expect(answer(await me(bar, key))).toEqual(EXPIRED)
    expect(answer(await call('GET', '/v1/account', key))).toEqual(EXPIRED)
    // Not even with the code it had used.
    expect(answer(await redeem(code, key))).toEqual(NOT_FOUND)
    expect((await me(bar, bystander.key)).status).toBe(200)
  })

  it('and coming back needs another code', async () => {
    const bar = await newMerchant()
    const { id, key } = await enter(bar)
    await change(bar, id, 'waiter', false)
    expect(answer(await newCode(bar, id))).toEqual(refusal(409, 'staff_inactive'))
    await change(bar, id, 'waiter')
    expect(answer(await me(bar, key))).toEqual(EXPIRED)
    expect(await accessOf(bar, id)).toBe('none')
    const again = newKey()
    expect((await redeem((await newCode(bar, id)).body.code, again)).status).toBe(200)
    expect((await me(bar, again)).body.id).toBe(id)
  })
})

describe('a code', () => {
  it.each([
    ['expired', `update orders.staff_access set created_at = now() - interval '2 days', expires_at = now() where code_hash = $1`],
    ['of a manager who no longer is', `update orders.staff_members set role = 'waiter' where id = (select created_by from orders.staff_access where code_hash = $1)`],
  ])('does not work when it is %s', async (_name, sql) => {
    const bar = await newMerchant()
    const { code } = (await newCode(bar, await add(bar))).body
    await query(sql, [hash(code)])
    expect(answer(await lookUp(code))).toEqual(NOT_FOUND)
    expect(answer(await redeem(code))).toEqual(NOT_FOUND)
  })

  it('works for one phone, even if two use it at once', async () => {
    const bar = await newMerchant()
    const { code } = (await newCode(bar, await add(bar))).body
    const [first, second] = await race(
      { table: 'merchants', id: bar.id },
      () => redeem(code),
      () => redeem(code),
    )
    expect([first.status, answer(second)]).toEqual([200, NOT_FOUND])
    expect(answer(await lookUp(code))).toEqual(NOT_FOUND)
  })

  it('is not for somebody with an account, or of another merchant', async () => {
    const [bar, other] = [await newMerchant(), await newMerchant()]
    const waiter = await bar.hire('waiter')
    expect(answer(await newCode(bar, waiter.staffId))).toEqual(refusal(409, 'has_account'))
    expect(answer(await newCode(other, await add(bar)))).toEqual(refusal(404, 'staff_not_found'))
  })

  it('answers the same to any that does not exist, and rejects malformed keys', async () => {
    const { code } = (await (async (bar) => newCode(bar, await add(bar)))(await newMerchant())).body
    for (const wrong of ['', 'x', code.slice(1), `${code} `]) {
      expect(answer(await lookUp(wrong))).toEqual(NOT_FOUND)
      expect(answer(await redeem(wrong))).toEqual(NOT_FOUND)
    }
    for (const key of [undefined, 1, '', 'qr_x', newKey().slice(3), `${newKey()}a`]) {
      const res = await call('POST', '/v1/access/redeem', undefined, { code, key })
      expect(answer(res)).toEqual(INVALID)
    }
    for (const key of [newKey(), 'qr_x']) {
      expect(answer(await call('GET', '/v1/account', key))).toEqual(EXPIRED)
    }
  })

  it('refuses the key of another phone', async () => {
    const bar = await newMerchant()
    const { key } = await enter(bar)
    const { code } = (await newCode(bar, await add(bar, 'Luis'))).body
    expect(answer(await redeem(code, key))).toEqual(refusal(409, 'request_conflict'))
  })

  it('is stored without itself or the key, which are never logged', async () => {
    const log = vi.spyOn(console, 'error').mockImplementation(() => {})
    const bar = await newMerchant()
    const { id, code, key } = await enter(bar)
    const [stored] = await query('select * from orders.staff_access where staff_member_id = $1', [id])
    expect([stored!.code_hash, stored!.key_hash]).toEqual([hash(code), hash(key)])
    await query('alter table orders.staff_access rename to hidden')
    try {
      expect((await redeem(code, key)).status).toBe(500)
      expect((await me(bar, key)).status).toBe(500)
    } finally {
      await query('alter table orders.hidden rename to staff_access')
    }
    const seen = JSON.stringify([stored, log.mock.calls])
    log.mockRestore()
    expect(seen).toContain('42P01')
    expect(seen).not.toContain(code)
    expect(seen).not.toContain(key)
  })
})

it('an account can still join a merchant that has somebody without one', async () => {
  const bar = await newMerchant()
  await enter(bar)
  const { token } = (await bar.manager.call('POST', '/manager/invitations', { role: 'waiter' })).body
  const person = await newPerson('Marta')
  expect((await person.call('POST', '/invitations/accept', { token })).status).toBe(200)
  expect((await bar.manager.call('GET', '/manager/staff')).body.staff).toHaveLength(3)
})
