import { createHmac, randomBytes, randomUUID } from 'node:crypto'
import { createServer, type IncomingMessage } from 'node:http'
import type { AddressInfo } from 'node:net'

type AuthSession = { id: string; userId: string; refreshTokens: string[] }
type Reply = { status: number; body?: unknown }

const API_KEY = 'sb_publishable_stub'
const SECRET = 'secret of the stub'

/**
 * A local stand-in for Supabase Auth. Tests never call the real one, which is shared and has
 * rate limits. Statuses, error codes and bodies are those observed in the real project on
 * 2026-12-23, and `refresh` follows its rotation rules.
 */
export class SupabaseStub {
  /** By email. The password of every user is `password`. */
  readonly users = new Map<string, { id: string; refusedWith?: string }>()
  readonly password = 'correct horse'
  /** Every request received, such as "GET user". */
  calls: string[] = []
  /** Set to answer everything with this instead, as in an outage. */
  outage: Reply | 'hang up' | undefined

  private readonly sessions = new Map<string, AuthSession>()
  private readonly server = createServer(async (req, res) => {
    const body = await readBody(req)
    if (this.outage === 'hang up') return void req.socket.destroy()
    const reply = this.outage ?? this.answer(req, body)
    res.writeHead(reply.status, { 'Content-Type': 'application/json' })
    res.end(reply.body === undefined ? undefined : JSON.stringify(reply.body))
  })

  /** Returns the bindings that make the API use this server. */
  async start(): Promise<Pick<Env, 'SUPABASE_URL' | 'SUPABASE_ANON_KEY'>> {
    await new Promise<void>((resolve) => this.server.listen(0, '127.0.0.1', resolve))
    const { port } = this.server.address() as AddressInfo
    return { SUPABASE_URL: `http://127.0.0.1:${port}`, SUPABASE_ANON_KEY: API_KEY }
  }

  async stop(): Promise<void> {
    this.server.closeAllConnections()
    await new Promise((resolve) => this.server.close(resolve))
  }

  /** Signs a user in directly, without the API. */
  openSession(userId: string, lifetimeSeconds = 3600) {
    const session = { id: randomUUID(), userId, refreshTokens: [newRefreshToken()] }
    this.sessions.set(session.id, session)
    return this.sessionBody(session, lifetimeSeconds)
  }

  get openSessions(): number {
    return this.sessions.size
  }

  private answer(req: IncomingMessage, body: any): Reply {
    const url = new URL(req.url ?? '', 'http://stub')
    const path = url.pathname.replace('/auth/v1/', '')
    this.calls.push(`${req.method} ${path}`)
    if (req.headers.apikey !== API_KEY) {
      return { status: 401, body: { message: 'Invalid API key', hint: 'Double check your API key.' } }
    }
    if (path === 'token' && url.searchParams.get('grant_type') === 'password') {
      return this.passwordGrant(body)
    }
    if (path === 'token') return this.refresh(body)
    const session = this.findSession(req.headers.authorization)
    if ('status' in session) return session
    if (path === 'user') return { status: 200, body: { id: session.userId, aud: 'authenticated' } }
    if (path === 'logout' && url.searchParams.get('scope') === 'local') {
      this.sessions.delete(session.id)
      return { status: 204 }
    }
    return failure(404, 'not_in_the_stub')
  }

  private passwordGrant({ email, password }: any): Reply {
    const user = this.users.get(email)
    if (user?.refusedWith) return failure(400, user.refusedWith)
    if (!user || password !== this.password) return failure(400, 'invalid_credentials')
    return { status: 200, body: this.openSession(user.id) }
  }

  /**
   * Each refresh token works once. The one before the current returns the current one, in case
   * the answer was lost. An older one means it was stolen, and ends the session.
   */
  private refresh({ refresh_token: token }: any): Reply {
    if (token.length < 12) return failure(400, 'validation_failed')
    const session = [...this.sessions.values()].find((s) => s.refreshTokens.includes(token))
    if (!session) return failure(400, 'refresh_token_not_found')
    const age = session.refreshTokens.length - 1 - session.refreshTokens.indexOf(token)
    if (age > 1) {
      this.sessions.delete(session.id)
      return failure(400, 'refresh_token_already_used')
    }
    if (age === 0) session.refreshTokens.push(newRefreshToken())
    return { status: 200, body: this.sessionBody(session, 3600) }
  }

  private findSession(authorization = ''): AuthSession | Reply {
    const [header = '', payload = '', signature] = authorization.replace('Bearer ', '').split('.')
    if (signature !== sign(`${header}.${payload}`)) return failure(403, 'bad_jwt')
    const claims = JSON.parse(Buffer.from(payload, 'base64url').toString())
    if (claims.exp * 1000 <= Date.now()) return failure(403, 'bad_jwt')
    return this.sessions.get(claims.session_id) ?? failure(403, 'session_not_found')
  }

  private sessionBody(session: AuthSession, lifetimeSeconds: number) {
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
      refresh_token: session.refreshTokens.at(-1)!,
      user: { id: session.userId, aud: 'authenticated' },
    }
  }
}

const newRefreshToken = () => randomBytes(6).toString('hex')
const sign = (content: string) => createHmac('sha256', SECRET).update(content).digest('base64url')
const failure = (code: number, error_code: string): Reply => ({
  status: code,
  body: { code, error_code, msg: 'Message of the stub' },
})

async function readBody(req: IncomingMessage): Promise<any> {
  let text = ''
  for await (const chunk of req) text += chunk
  return text ? JSON.parse(text) : undefined
}
