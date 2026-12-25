// @ts-check
import { createHmac, randomBytes, randomUUID } from 'node:crypto'
import { createServer } from 'node:http'

/**
 * @typedef {{ id: string, userId: string, refreshTokens: string[] }} AuthSession
 * @typedef {{ status: number, body?: unknown }} Reply
 */

export const API_KEY = 'sb_publishable_stub'
const SECRET = 'secret of the stub'

/**
 * A stand-in for Supabase Auth with only what the API uses. It is the base of the one for
 * development (accounts.mjs) and of the one for the tests (api/test/supabase-stub.ts), which say
 * where the users are.
 *
 * Statuses, error codes and bodies are those observed in the real project on 2026-12-23, and
 * `refresh` follows its rotation rules. Sign-up has never been tried there: it follows the source
 * of supabase/auth, internal/api/signup.go.
 */
export class LocalAuthServer {
  /** False when the project verifies emails: signing up then does not sign in. */
  autoconfirm = true
  /** In memory: a restart signs everybody out. @type {Map<string, AuthSession>} */
  sessions = new Map()

  server = createServer(async (req, res) => {
    /** @type {Reply | undefined} */
    let reply
    try {
      reply = await this.answer(req, await readBody(req))
    } catch (err) {
      // Never the body, which has a password.
      console.error('Local auth failed:', err instanceof SyntaxError ? 'malformed JSON' : err)
      reply = failure(500, 'unexpected_failure')
    }
    if (!reply) return void req.socket.destroy()
    res.writeHead(reply.status, { 'Content-Type': 'application/json' })
    res.end(reply.body === undefined ? undefined : JSON.stringify(reply.body))
  })

  /**
   * The user with that email and password, or the error code of Supabase.
   * @param {string} _email in lowercase
   * @param {string} _password
   * @returns {Promise<{ id: string } | { refusedWith: string }>}
   */
  async signIn(_email, _password) {
    throw new Error('Not implemented')
  }

  /**
   * Saves a new user and returns its id, or undefined if the email is taken.
   * @param {string} _email in lowercase
   * @param {string} _password
   * @returns {Promise<string | undefined>}
   */
  async createUser(_email, _password) {
    throw new Error('Not implemented')
  }

  /**
   * @param {string} _password
   * @returns {boolean}
   */
  isWeak(_password) {
    return false
  }

  /** Listens on a free port of this computer only. Returns the bindings that make the API use it. */
  async start() {
    await new Promise((resolve, reject) => {
      this.server.once('error', reject)
      this.server.listen(0, '127.0.0.1', () => resolve(undefined))
    })
    const { port } = /** @type {import('node:net').AddressInfo} */ (this.server.address())
    return { SUPABASE_URL: `http://127.0.0.1:${port}`, SUPABASE_ANON_KEY: API_KEY }
  }

  async stop() {
    this.server.closeAllConnections()
    await new Promise((resolve) => this.server.close(resolve))
  }

  /**
   * Signs a user in directly, without the API.
   * @param {string} userId
   */
  openSession(userId, lifetimeSeconds = 3600) {
    const session = { id: randomUUID(), userId, refreshTokens: [newRefreshToken()] }
    this.sessions.set(session.id, session)
    return sessionBody(session, lifetimeSeconds)
  }

  /**
   * Without an answer, it hangs up.
   * @param {import('node:http').IncomingMessage} req
   * @param {any} body
   * @returns {Promise<Reply | undefined>}
   */
  async answer(req, body) {
    const { path, searchParams } = readUrl(req)
    if (req.headers.apikey !== API_KEY) {
      return { status: 401, body: { message: 'Invalid API key', hint: 'Double check your API key.' } }
    }
    if (path === 'token' && searchParams.get('grant_type') === 'password') {
      const user = await this.signIn(body.email.toLowerCase(), body.password)
      if ('refusedWith' in user) return failure(400, user.refusedWith)
      return { status: 200, body: this.openSession(user.id) }
    }
    if (path === 'token') return this.refresh(body.refresh_token)
    if (path === 'signup') return this.signUp(body.email.toLowerCase(), body.password)

    const session = this.findSession(req.headers.authorization)
    if ('status' in session) return session
    if (path === 'user') return { status: 200, body: { id: session.userId, aud: 'authenticated' } }
    if (path === 'logout' && searchParams.get('scope') === 'local') {
      this.sessions.delete(session.id)
      return { status: 204 }
    }
    return failure(404, 'not_in_the_stub')
  }

  /**
   * @param {string} email
   * @param {string} password
   * @returns {Promise<Reply>}
   */
  async signUp(email, password) {
    if (Buffer.byteLength(password) > 72) return failure(400, 'validation_failed')
    if (this.isWeak(password)) {
      const weak_password = { reasons: ['pwned'] }
      return { status: 422, body: { code: 422, error_code: 'weak_password', weak_password } }
    }
    if (!/^[^\s@]+@[^\s@]+$/.test(email)) return failure(400, 'validation_failed')
    const id = await this.createUser(email, password)
    if (this.autoconfirm) {
      return id ? { status: 200, body: this.openSession(id) } : failure(422, 'user_already_exists')
    }
    const unconfirmed = { aud: 'authenticated', email, confirmation_sent_at: 'now' }
    if (id) return { status: 200, body: { id, ...unconfirmed, identities: [{ provider: 'email' }] } }
    // An invented user, so that nobody learns that the email has an account.
    return { status: 200, body: { id: randomUUID(), ...unconfirmed, identities: [] } }
  }

  /**
   * Each refresh token works once. The one before the current returns the current one, in case
   * the answer was lost. An older one means it was stolen, and ends the session.
   * @param {string} token
   * @returns {Reply}
   */
  refresh(token) {
    if (token.length < 12) return failure(400, 'validation_failed')
    const session = [...this.sessions.values()].find((s) => s.refreshTokens.includes(token))
    if (!session) return failure(400, 'refresh_token_not_found')
    const age = session.refreshTokens.length - 1 - session.refreshTokens.indexOf(token)
    if (age > 1) {
      this.sessions.delete(session.id)
      return failure(400, 'refresh_token_already_used')
    }
    if (age === 0) session.refreshTokens.push(newRefreshToken())
    return { status: 200, body: sessionBody(session, 3600) }
  }

  /**
   * @param {string} [authorization]
   * @returns {AuthSession | Reply}
   */
  findSession(authorization = '') {
    const [header = '', payload = '', signature] = authorization.replace('Bearer ', '').split('.')
    if (signature !== sign(`${header}.${payload}`)) return failure(403, 'bad_jwt')
    const claims = JSON.parse(Buffer.from(payload, 'base64url').toString())
    if (claims.exp * 1000 <= Date.now()) return failure(403, 'bad_jwt')
    return this.sessions.get(claims.session_id) ?? failure(403, 'session_not_found')
  }
}

/** @param {import('node:http').IncomingMessage} req */
export function readUrl(req) {
  const { pathname, searchParams } = new URL(req.url ?? '', 'http://stub')
  return { path: pathname.replace('/auth/v1/', ''), searchParams }
}

/**
 * @param {AuthSession} session
 * @param {number} lifetimeSeconds
 */
function sessionBody(session, lifetimeSeconds) {
  const exp = Math.floor(Date.now() / 1000) + lifetimeSeconds
  const content = [
    { alg: 'HS256', typ: 'JWT' },
    { sub: session.userId, session_id: session.id, exp, jti: randomUUID() },
  ]
    .map((part) => Buffer.from(JSON.stringify(part)).toString('base64url'))
    .join('.')
  return {
    access_token: `${content}.${sign(content)}`,
    token_type: 'bearer',
    expires_in: lifetimeSeconds,
    expires_at: exp,
    refresh_token: /** @type {string} */ (session.refreshTokens.at(-1)),
    user: { id: session.userId, aud: 'authenticated' },
  }
}

const newRefreshToken = () => randomBytes(6).toString('hex')
/** @param {string} content */
const sign = (content) => createHmac('sha256', SECRET).update(content).digest('base64url')
/**
 * @param {number} status
 * @param {string} error_code
 * @returns {Reply}
 */
const failure = (status, error_code) => ({
  status,
  body: { code: status, error_code, msg: 'Message of the stub' },
})

/** @param {import('node:http').IncomingMessage} req */
async function readBody(req) {
  let text = ''
  for await (const chunk of req.setEncoding('utf8')) text += chunk
  return text ? JSON.parse(text) : undefined
}
