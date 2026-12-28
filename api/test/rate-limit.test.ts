import { beforeEach, describe, expect, it } from 'vitest'
import { email, refusal, answer, useStaffApi } from './staff-support'

const { call, supabase, env } = useStaffApi()

/** Counts like Cloudflare, without the minute that makes it start again. */
function limiter(max: number) {
  const seen = new Map<string, number>()
  return {
    keys: seen,
    limit: async ({ key }: { key: string }) => {
      seen.set(key, (seen.get(key) ?? 0) + 1)
      return { success: seen.get(key)! <= max }
    },
  }
}

const TOO_MANY = refusal(429, 'too_many_requests')
const login = (address: string, password = 'wrong') =>
  call('POST', '/v1/auth/login', undefined, { email: address, password })

let signIn: ReturnType<typeof limiter>
beforeEach(() => {
  signIn = limiter(5)
  Object.assign(env, { SIGN_IN_LIMIT: signIn, ENTRY_LIMIT: limiter(30) })
})

describe('attempts to sign in', () => {
  it('are stopped for one email, however it is written, without asking Supabase', async () => {
    const address = email('waiter')
    for (let i = 0; i < 5; i++) expect((await login(address)).status).toBe(401)
    const asked = supabase.calls.length
    expect(answer(await login(address, supabase.password))).toEqual(TOO_MANY)
    expect(answer(await login(address.toUpperCase()))).toEqual(TOO_MANY)
    expect(supabase.calls).toHaveLength(asked)
    // Whoever works beside them, with the same address, can still come in.
    expect((await login(email('manager'), supabase.password)).status).toBe(200)
    expect([...signIn.keys.keys()].join()).not.toContain(address)
  })

  it('are stopped for one address that tries many emails', async () => {
    for (let i = 0; i < 30; i++) expect((await login(`no${i}@example.com`)).status).toBe(401)
    expect(answer(await login('another@example.com'))).toEqual(TOO_MANY)
  })
})

it('sign-ups are stopped', async () => {
  const signUp = (n: number) =>
    call('POST', '/v1/auth/sign-up', undefined, {
      email: `new${n}@example.com`,
      name: 'Nueva',
      password: 'a long password',
    })
  for (let i = 0; i < 5; i++) expect((await signUp(i)).status).toBe(200)
  expect(answer(await signUp(5))).toEqual(TOO_MANY)
})

it('codes and invitations cannot be guessed at speed', async () => {
  const token = 'x'.repeat(43)
  for (const path of ['/v1/invitations/lookup', '/v1/access/lookup']) {
    env.ENTRY_LIMIT = limiter(2)
    const send = () => call('POST', path, undefined, path.includes('access') ? { code: token } : { token })
    const first = await send()
    expect([400, 429], path).not.toContain(first.status)
    await send()
    expect(answer(await send()), path).toEqual(TOO_MANY)
  }
})
