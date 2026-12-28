import type { Context } from 'hono'
import { ApiError } from '../errors'
import { sha256 } from '../hash'

type RateLimited = Context<{ Bindings: Env }>

/**
 * Slows down whoever tries passwords. It counts by address and email, not only by email, so that
 * nobody can keep somebody else out by failing on purpose.
 */
export async function limitSignIn(c: RateLimited, email: string): Promise<void> {
  await limitEntry(c)
  await check(c.env.SIGN_IN_LIMIT, `login:${await sha256(`${address(c)} ${email.toLowerCase()}`)}`)
}

export async function limitSignUp(c: RateLimited): Promise<void> {
  await limitEntry(c)
  await check(c.env.SIGN_IN_LIMIT, `sign-up:${address(c)}`)
}

/** For everything open to somebody who is not signed in. A whole bar shares one address. */
export function limitEntry(c: RateLimited): Promise<void> {
  return check(c.env.ENTRY_LIMIT, address(c))
}

/** Each phone can only try its own alerts, so it counts by phone. */
export async function limitPushTest(c: RateLimited, endpoint: string): Promise<void> {
  await check(c.env.SIGN_IN_LIMIT, `push-test:${await sha256(endpoint)}`)
}

/** Set by Cloudflare, which overwrites whatever the client sends. */
const address = (c: RateLimited) => c.req.header('CF-Connecting-IP') ?? 'unknown'

async function check(limit: RateLimit, key: string): Promise<void> {
  const { success } = await limit.limit({ key })
  if (!success) throw new ApiError(429, 'too_many_requests')
}
