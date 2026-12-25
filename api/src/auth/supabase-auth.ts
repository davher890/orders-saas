import { logError } from '../db/client'
import { ApiError } from '../errors'
import { TokenCache } from './token-cache'

/**
 * The only code that talks to Supabase Auth, always with the publishable key.
 *
 * Supabase says who someone is, never whether they may use this API: the project has users of
 * other applications. That is decided by staff_members, in access.ts.
 */

export type Session = {
  userId: string
  accessToken: string
  refreshToken: string
  expiresIn: number
}

// The most a session closed elsewhere can go unnoticed.
const cache = new TokenCache(1000, 60_000)

export async function signIn(env: Env, email: string, password: string): Promise<Session> {
  const answer = await callAuth(env, 'POST', 'token?grant_type=password', {
    body: { email, password },
  })
  // A banned user gets the same answer, because Supabase says so before checking the password.
  const refused = ['invalid_credentials', 'validation_failed', 'email_not_confirmed', 'user_banned']
  if (refused.includes(answer.errorCode)) throw new ApiError(401, 'invalid_credentials')
  return readSession('sign-in', answer)
}

/**
 * Creates an account and signs it in. It gives Supabase nothing but the email and the password:
 * the name is ours, and the project is shared with another application.
 */
export async function signUp(env: Env, email: string, password: string): Promise<Session> {
  // Supabase refuses more than 72 bytes with the same code as a badly written email.
  if (Buffer.byteLength(password) > 72) throw new ApiError(400, 'weak_password')
  const answer = await callAuth(env, 'POST', 'signup', { body: { email, password } })
  const taken = ['user_already_exists', 'email_exists']
  if (taken.includes(answer.errorCode)) throw new ApiError(409, 'email_taken')
  if (answer.errorCode === 'weak_password') throw new ApiError(400, 'weak_password')
  const malformed = ['validation_failed', 'email_address_invalid']
  if (malformed.includes(answer.errorCode)) throw new ApiError(400, 'invalid_request')

  // A user without a session means that the project verifies emails, which is not supported yet.
  if (answer.ok && answer.body?.id && !answer.body.access_token) {
    // For an email that already has an account, Supabase then invents a user without identities.
    if (answer.body.identities?.length === 0) throw new ApiError(409, 'email_taken')
    console.error('Supabase Auth requires email verification: sign-up cannot work')
    throw new ApiError(503, 'try_again')
  }
  return readSession('sign-up', answer)
}

export async function refreshSession(env: Env, refreshToken: string): Promise<Session> {
  const answer = await callAuth(env, 'POST', 'token?grant_type=refresh_token', {
    body: { refresh_token: refreshToken },
  })
  const ended = [
    'refresh_token_not_found',
    'refresh_token_already_used',
    'session_not_found',
    'session_expired',
    'validation_failed',
    'user_not_found',
    'user_banned',
  ]
  if (ended.includes(answer.errorCode)) throw new ApiError(401, 'session_expired')
  return readSession('refresh', answer)
}

/** Ends only the session of this token. Its refresh token stops working too. */
export async function signOut(env: Env, accessToken: string): Promise<void> {
  await cache.delete(accessToken)
  const answer = await callAuth(env, 'POST', 'logout?scope=local', { accessToken })
  // Already signed out: a retry.
  if (answer.ok || answer.errorCode === 'session_not_found') return
  throwRejectedToken('sign-out', answer)
}

/** Validates an access token and returns its user. Nothing in it is trusted before this. */
export async function authenticate(env: Env, accessToken: string): Promise<string> {
  const cached = await cache.get(accessToken)
  if (cached) return cached

  const answer = await callAuth(env, 'GET', 'user', { accessToken })
  if (!answer.ok) return throwRejectedToken('token check', answer)
  const userId = answer.body?.id
  if (typeof userId !== 'string') return throwUnexpected('token check', answer)
  await cache.set(accessToken, userId)
  return userId
}

type Answer = { ok: boolean; status: number; errorCode: string; body: any }

async function callAuth(
  env: Env,
  method: 'GET' | 'POST',
  path: string,
  { body, accessToken }: { body?: unknown; accessToken?: string },
): Promise<Answer> {
  const url = new URL(`/auth/v1/${path}`, env.SUPABASE_URL)
  try {
    const res = await fetch(url, {
      method,
      headers: {
        apikey: env.SUPABASE_ANON_KEY,
        'Content-Type': 'application/json',
        ...(accessToken ? { Authorization: `Bearer ${accessToken}` } : {}),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
      // Never send credentials on to wherever a redirect points.
      redirect: 'manual',
      signal: AbortSignal.timeout(8000),
    })
    const parsed = parseJson(await res.text())
    const errorCode = !res.ok && typeof parsed?.error_code === 'string' ? parsed.error_code : ''
    return { ok: res.ok, status: res.status, errorCode, body: parsed }
  } catch (err) {
    logError('Supabase Auth did not answer', err)
    throw new ApiError(503, 'try_again')
  }
}

/** Drops the parser's error: its message quotes the text, which can contain tokens. */
function parseJson(text: string): any {
  try {
    return JSON.parse(text)
  } catch {
    return undefined
  }
}

async function readSession(action: string, answer: Answer): Promise<Session> {
  if (answer.status === 429) throw new ApiError(429, 'too_many_requests')
  const { access_token, refresh_token, expires_in, user } = answer.body ?? {}
  if (
    !answer.ok ||
    typeof access_token !== 'string' ||
    typeof refresh_token !== 'string' ||
    typeof expires_in !== 'number' ||
    typeof user?.id !== 'string'
  ) {
    return throwUnexpected(action, answer)
  }
  await cache.set(access_token, user.id)
  return {
    userId: user.id,
    accessToken: access_token,
    refreshToken: refresh_token,
    expiresIn: expires_in,
  }
}

function throwRejectedToken(action: string, answer: Answer): never {
  // Only the errors about the token itself. A wrong API key is also a 401, without a code, and
  // must not sign everybody out.
  const rejected = [
    'bad_jwt',
    'no_authorization',
    'session_not_found',
    'session_expired',
    'user_not_found',
    'user_banned',
  ]
  if (rejected.includes(answer.errorCode)) throw new ApiError(401, 'session_expired')
  return throwUnexpected(action, answer)
}

/** Rate limits, outages and wrong configuration. */
function throwUnexpected(action: string, { status, errorCode }: Answer): never {
  console.error(`Supabase Auth failed at ${action}: HTTP ${status} ${errorCode}`)
  throw new ApiError(503, 'try_again')
}
