import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { TokenCache } from '../src/auth/token-cache'
import { answer, email, refusal, staffId, useStaffApi, userId } from './staff-support'
import { merchantId } from './support'

const { call, query, supabase, env, newPerson } = useStaffApi()

const login = (address = email('waiter'), password = supabase.password) =>
  call('POST', '/v1/auth/login', undefined, { email: address, password })
const refresh = (token: string) =>
  call('POST', '/v1/auth/refresh', undefined, { refresh_token: token })
const logout = (token: string) => call('POST', '/v1/auth/logout', token)
const me = (token?: string) => call('GET', '/v1/staff/me', token, undefined, merchantId(1))
const EXPIRED = refusal(401, 'session_expired')
const NOT_STAFF = refusal(403, 'not_staff')
const TRY_AGAIN = refusal(503, 'try_again')
const gaviota = (role: string) => ({
  id: merchantId(1),
  name: 'Bar La Gaviota Inventada',
  role,
})
const luna = (role: string) => ({ id: merchantId(2), name: 'Cafetería Luna Ficticia', role })
/** Nothing listens there. */
const NO_DATABASE = { connectionString: 'postgresql://nobody:unused@127.0.0.1:1/none' }

let log: ReturnType<typeof vi.spyOn>
beforeEach(() => {
  log = vi.spyOn(console, 'error').mockImplementation(() => {})
})
afterEach(() => {
  delete env.HYPERDRIVE
  vi.useRealTimers()
  vi.restoreAllMocks()
})

describe('sign-up', () => {
  const person = { email: 'ana@example.com', name: 'Ana 🌊', password: 'a long password' }
  const signUp = (change: object = {}) =>
    call('POST', '/v1/auth/sign-up', undefined, { ...person, ...change })
  const names = async () =>
    (await query(`select display_name from orders.accounts where user_id::text not like '9000%'`)).map(
      (row) => row.display_name,
    )
  beforeEach(async () => {
    supabase.users.delete(person.email)
    await query(`delete from auth.users where id::text not like '9000%'`)
  })

  it('creates the account with its name and signs in', async () => {
    const res = await signUp({ email: ` ${person.email} `, name: '  Ana 🌊 ' })
    expect(answer(res)).toEqual([
      200,
      {
        access_token: expect.any(String),
        refresh_token: expect.any(String),
        expires_in: 3600,
        account: { name: 'Ana 🌊', merchants: [] },
      },
    ])
    expect(res.headers.get('Cache-Control')).toBe('no-store')
    expect(answer(await call('GET', '/v1/account', res.body.access_token))).toEqual([
      200,
      res.body.account,
    ])
    expect((await login(person.email, person.password)).body.account).toEqual(res.body.account)
    expect(log).not.toHaveBeenCalled()
  })

  it('does not give the name to Supabase', async () => {
    await signUp()
    expect(supabase.signUps).toEqual([{ email: person.email, password: person.password }])
  })

  it.each([true, false])('refuses an email that has an account (autoconfirm: %s)', async (on) => {
    supabase.autoconfirm = on
    const sessions = supabase.openSessions
    expect(answer(await signUp({ email: email('waiter') }))).toEqual(refusal(409, 'email_taken'))
    expect(await names()).toEqual([])
    expect(supabase.openSessions).toBe(sessions)
  })

  it('cannot work while the project verifies emails, and says so in the log', async () => {
    supabase.autoconfirm = false
    expect(answer(await signUp())).toEqual(TRY_AGAIN)
    expect(await names()).toEqual([])
    const logged = JSON.stringify(log.mock.calls)
    expect(logged).toContain('email verification')
    expect(logged).not.toContain('ana@')
  })

  it('passes on what Supabase thinks of the email and the password', async () => {
    expect(answer(await signUp({ password: '12345678' }))).toEqual(refusal(400, 'weak_password'))
    expect(answer(await signUp({ email: 'ana' }))).toEqual(refusal(400, 'invalid_request'))
    supabase.outage = { status: 400, body: { code: 400, error_code: 'email_address_invalid' } }
    expect(answer(await signUp())).toEqual(refusal(400, 'invalid_request'))
    for (const error_code of ['over_request_rate_limit', 'over_email_send_rate_limit']) {
      supabase.outage = { status: 429, body: { code: 429, error_code } }
      expect(answer(await signUp())).toEqual(refusal(429, 'too_many_requests'))
    }
    expect(log).not.toHaveBeenCalled()
  })

  it('refuses a password of 72 characters that takes more bytes than Supabase admits', async () => {
    expect(answer(await signUp({ password: 'ñ'.repeat(72) }))).toEqual(refusal(400, 'weak_password'))
    expect(supabase.calls).toEqual([])
    expect((await signUp({ password: 'ñ'.repeat(36) })).status).toBe(200)
  })

  it.each([
    ['is down', { status: 502, body: '<html>' }],
    ['hangs up', 'hang up' as const],
    ['has sign-up disabled', { status: 422, body: { code: 422, error_code: 'signup_disabled' } }],
    ['returns something else', { status: 200, body: { hello: 'world' } }],
  ])('returns 503 when Supabase %s', async (_name, outage) => {
    supabase.outage = outage
    expect(answer(await signUp())).toEqual(TRY_AGAIN)
    expect(log).toHaveBeenCalled()
  })

  it('still signs in if the name cannot be saved, and the app can send it again', async () => {
    env.HYPERDRIVE = NO_DATABASE as Env['HYPERDRIVE']
    const res = await signUp()
    expect([res.status, res.body.account]).toEqual([200, { name: null, merchants: [] }])
    delete env.HYPERDRIVE
    const token = res.body.access_token
    expect((await call('GET', '/v1/account', token)).body.name).toBeNull()
    const saved = await call('PUT', '/v1/account', token, { name: person.name })
    expect(answer(saved)).toEqual([200, { name: person.name, merchants: [] }])
    for (const secret of ['ana@', 'Ana', person.password, token]) {
      expect(JSON.stringify(log.mock.calls)).not.toContain(secret)
    }
  })

  it.each([
    undefined,
    {},
    { email: undefined },
    { email: ' ' },
    { name: undefined },
    { name: '   ' },
    { name: 'a'.repeat(61) },
    { name: 'a\0' },
    { name: '\ud83e' },
    { password: '1234567' },
    { password: 'a'.repeat(73) },
    { password: undefined },
    { role: 'manager' },
  ])('rejects malformed data without asking Supabase: %#', async (change) => {
    const body = change && Object.keys(change).length > 0 ? { ...person, ...change } : change
    const res = await call('POST', '/v1/auth/sign-up', undefined, body)
    expect(answer(res)).toEqual(refusal(400, 'invalid_request'))
    expect(supabase.calls).toEqual([])
  })
})

describe('login', () => {
  it('returns the tokens and the account, never to be stored', async () => {
    const res = await login(`  ${email('waiter')} `)
    expect(res.status).toBe(200)
    expect(res.headers.get('Cache-Control')).toBe('no-store')
    expect(res.body).toEqual({
      access_token: expect.any(String),
      refresh_token: expect.any(String),
      expires_in: 3600,
      account: { name: 'Camarera de prueba', merchants: [gaviota('waiter')] },
    })
  })

  it('lists every merchant where the person is active, with the role in each', async () => {
    expect((await login(email('waiter2'))).body.account).toEqual({
      name: 'Camarero de prueba',
      merchants: [gaviota('waiter'), luna('manager')],
    })
    await query('update orders.staff_members set is_active = false where merchant_id = $1', [
      merchantId(1),
    ])
    expect((await login(email('waiter2'))).body.account.merchants).toEqual([luna('manager')])
  })

  it('accepts an account of the other application, still without a name', async () => {
    const { id } = await newPerson(null)
    supabase.users.set('customer@example.com', { id })
    expect((await login('customer@example.com')).body.account).toEqual({ name: null, merchants: [] })
  })

  it('leaves no session open if it cannot answer', async () => {
    const before = supabase.openSessions
    env.HYPERDRIVE = NO_DATABASE as Env['HYPERDRIVE']
    expect(answer(await login())).toEqual(TRY_AGAIN)
    await expect.poll(() => supabase.openSessions).toBe(before)
  })

  it('gives the same answer to a wrong password, an unknown email and a banned user', async () => {
    supabase.users.set('banned@example.com', { id: userId('waiter'), refusedWith: 'user_banned' })
    for (const attempt of [
      login(email('waiter'), 'wrong'),
      login('nobody@example.com'),
      login('not an email'),
      login('banned@example.com'),
    ]) {
      expect(answer(await attempt)).toEqual([401, { error: 'invalid_credentials' }])
    }
    expect(log).not.toHaveBeenCalled()
  })

  it.each([
    undefined,
    '{"password": "hunter2',
    {},
    { email: 'a@example.com' },
    { email: '', password: 'x' },
    { email: 'a@example.com', password: '' },
    { email: 'a@example.com', password: 1 },
    { email: 'a@example.com', password: 'x', role: 'manager' },
    { email: 'a@example.com', password: 'x'.repeat(65 * 1024) },
  ])('rejects malformed data without asking Supabase: %#', async (body) => {
    const res = await call('POST', '/v1/auth/login', undefined, body)
    expect(answer(res)).toEqual([400, { error: 'invalid_request' }])
    expect(supabase.calls).toEqual([])
  })
})

describe('refresh', () => {
  it('returns new tokens and the account', async () => {
    const first = (await login()).body
    const res = await refresh(first.refresh_token)
    expect(res.status).toBe(200)
    expect(res.headers.get('Cache-Control')).toBe('no-store')
    expect(res.body).toEqual({
      ...first,
      access_token: expect.any(String),
      refresh_token: expect.any(String),
    })
    expect(res.body.refresh_token).not.toBe(first.refresh_token)
    expect((await me(res.body.access_token)).status).toBe(200)
  })

  it('accepts a repeat when the answer was lost, but not an older token', async () => {
    const first = (await login()).body
    const second = (await refresh(first.refresh_token)).body
    const repeat = await refresh(first.refresh_token)
    expect([repeat.status, repeat.body.refresh_token]).toEqual([200, second.refresh_token])

    const third = (await refresh(second.refresh_token)).body
    expect(answer(await refresh(first.refresh_token))).toEqual(EXPIRED)
    // Supabase takes it as stolen and ends the whole session.
    expect(answer(await refresh(third.refresh_token))).toEqual(EXPIRED)
  })

  it('rejects unknown tokens and malformed requests', async () => {
    expect(answer(await refresh('abcdefabcdef'))).toEqual(EXPIRED)
    expect(answer(await refresh('x'))).toEqual(EXPIRED)
    expect((await call('POST', '/v1/auth/refresh', undefined, {})).status).toBe(400)
  })

  it('works for somebody who no longer belongs to any merchant', async () => {
    const { refresh_token } = (await login()).body
    await query('update orders.staff_members set is_active = false')
    expect((await refresh(refresh_token)).body.account).toEqual({
      name: 'Camarera de prueba',
      merchants: [],
    })
  })
})

describe('logout', () => {
  it('ends only this session, at once, and can be repeated', async () => {
    const [one, two] = [(await login()).body, (await login()).body]
    const res = await logout(one.access_token)
    expect([res.status, res.body]).toEqual([204, undefined])
    expect(res.headers.get('Cache-Control')).toBe('no-store')

    expect(answer(await me(one.access_token))).toEqual(EXPIRED)
    expect(answer(await refresh(one.refresh_token))).toEqual(EXPIRED)
    expect((await logout(one.access_token)).status).toBe(204)
    expect((await me(two.access_token)).body.on_shift_since).not.toBeNull()
  })

  it('works for somebody who has just been deactivated', async () => {
    const { access_token } = (await login()).body
    await query('update orders.staff_members set is_active = false')
    expect((await logout(access_token)).status).toBe(204)
  })

  it('asks for a new token when this one has expired, because the session is still open', async () => {
    expect(answer(await logout(supabase.openSession(userId('waiter'), -1).access_token))).toEqual(
      EXPIRED,
    )
    expect(answer(await call('POST', '/v1/auth/logout'))).toEqual(EXPIRED)
  })
})

describe('access token', () => {
  it('rejects a missing, malformed, expired or altered token', async () => {
    const { access_token } = (await login()).body
    const [header, payload, signature] = access_token.split('.')
    const claims = JSON.parse(Buffer.from(payload, 'base64url').toString())
    const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')
    const asManager = encode({ ...claims, sub: userId('manager') })

    // The valid token is cached, and that must not help any of these.
    expect((await me(access_token)).status).toBe(200)
    for (const token of [
      undefined,
      'abc',
      'a.b',
      'a.b.c d',
      `${header}.${asManager}.${signature}`,
      `${encode({ alg: 'none' })}.${asManager}.x`,
      `${header}.${payload}.${signature.slice(0, -2)}xx`,
      supabase.openSession(userId('waiter'), -1).access_token,
    ]) {
      expect(answer(await me(token)), token).toEqual(EXPIRED)
    }
  })

  it('asks Supabase once a minute, and staff_members every time', async () => {
    vi.useFakeTimers({ toFake: ['Date'] })
    const { access_token } = supabase.openSession(userId('waiter'))
    const checks = () => supabase.calls.filter((name) => name === 'GET user').length
    await me(access_token)
    vi.setSystemTime(Date.now() + 59_000)
    expect((await me(access_token)).status).toBe(200)
    expect(checks()).toBe(1)

    await query(`update orders.staff_members set role = 'station' where id = $1`, [
      staffId('waiter'),
    ])
    expect((await me(access_token)).body.role).toBe('station')
    await query('update orders.staff_members set is_active = false')
    expect(answer(await me(access_token))).toEqual(NOT_STAFF)
    expect(checks()).toBe(1)

    vi.setSystemTime(Date.now() + 2_000)
    await me(access_token)
    expect(checks()).toBe(2)
  })

  it('stops accepting a cached token when it expires', async () => {
    vi.useFakeTimers({ toFake: ['Date'] })
    const { access_token } = supabase.openSession(userId('waiter'), 20)
    expect((await me(access_token)).status).toBe(200)
    vi.setSystemTime(Date.now() + 21_000)
    expect(answer(await me(access_token))).toEqual(EXPIRED)
  })

  it('does not remember failures', async () => {
    const { access_token } = supabase.openSession(userId('waiter'))
    supabase.outage = { status: 500, body: { code: 500, error_code: 'unexpected_failure' } }
    expect(answer(await me(access_token))).toEqual(TRY_AGAIN)
    supabase.outage = undefined
    expect((await me(access_token)).status).toBe(200)
  })
})

describe('Supabase failures', () => {
  const key = { message: 'Invalid API key', hint: 'Double check your API key.' }

  it.each([
    ['is down', { status: 502, body: '<html>' }],
    ['hangs up', 'hang up' as const],
    // It must not look like an expired session, or everybody would be signed out.
    ['rejects the API key', { status: 401, body: key }],
    ['redirects', { status: 307 }],
    ['returns something else', { status: 200, body: { hello: 'world' } }],
  ])('returns 503 when it %s', async (_name, outage) => {
    const { access_token, refresh_token } = supabase.openSession(userId('waiter'))
    supabase.outage = outage
    expect(answer(await login())).toEqual(TRY_AGAIN)
    expect(answer(await refresh(refresh_token))).toEqual(TRY_AGAIN)
    expect(answer(await me(access_token))).toEqual(TRY_AGAIN)
    expect(log).toHaveBeenCalled()
  })

  it('passes on its rate limit only where the person can act on it', async () => {
    const { access_token, refresh_token } = supabase.openSession(userId('waiter'))
    supabase.outage = { status: 429, body: { code: 429, error_code: 'over_request_rate_limit' } }
    expect(answer(await login())).toEqual([429, { error: 'too_many_requests' }])
    expect(answer(await refresh(refresh_token))).toEqual([429, { error: 'too_many_requests' }])
    expect(answer(await me(access_token))).toEqual(TRY_AGAIN)
  })

  it('never logs emails, passwords, tokens or keys', async () => {
    const { access_token, refresh_token } = supabase.openSession(userId('waiter'))
    for (const outage of ['hang up' as const, { status: 500, body: { refresh_token } }]) {
      supabase.outage = outage
      await login(email('waiter'), 'my password')
      await refresh(refresh_token)
      await me(access_token)
      await logout(access_token)
    }
    const logged = JSON.stringify(log.mock.calls)
    expect(log.mock.calls.length).toBeGreaterThanOrEqual(8)
    for (const secret of [
      email('waiter'),
      'my password',
      access_token,
      refresh_token,
      env.SUPABASE_ANON_KEY!,
    ]) {
      expect(logged).not.toContain(secret)
    }
  })
})

describe('TokenCache', () => {
  const token = (exp: number, n = 0) =>
    `h.${Buffer.from(JSON.stringify({ exp, n })).toString('base64url')}.s`
  const inAnHour = () => Date.now() / 1000 + 3600

  it('drops the oldest entries when it is full', async () => {
    const cache = new TokenCache(3, 60_000)
    const tokens = [0, 1, 2, 3, 4].map((n) => token(inAnHour(), n))
    for (const each of tokens) await cache.set(each, each)
    expect(cache.size).toBe(3)
    expect(await Promise.all(tokens.map((each) => cache.get(each)))).toEqual([
      undefined,
      undefined,
      ...tokens.slice(2),
    ])
  })

  it('ignores a token without a readable expiry', async () => {
    const cache = new TokenCache(3, 60_000)
    for (const bad of ['', 'a.b.c', `h.${Buffer.from('{}').toString('base64url')}.s`]) {
      await cache.set(bad, 'user')
      expect(await cache.get(bad)).toBeUndefined()
    }
    expect(cache.size).toBe(0)
  })
})
