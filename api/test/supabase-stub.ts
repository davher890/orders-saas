import { randomUUID } from 'node:crypto'
import type { IncomingMessage } from 'node:http'
import { LocalAuthServer, readUrl } from '../../scripts/local-auth/server.mjs'

type Reply = { status: number; body?: unknown }

/**
 * The stand-in for Supabase Auth of the tests, which never call the real one: it is shared and has
 * rate limits. How it answers is in scripts/local-auth/server.mjs, also used in development.
 */
export class SupabaseStub extends LocalAuthServer {
  /** By email. The password of every user is `password`, unless they signed up with another. */
  readonly users = new Map<string, { id: string; refusedWith?: string; password?: string }>()
  readonly password = 'correct horse'
  /** Every request received, such as "GET user". */
  calls: string[] = []
  /** Set to answer everything with this instead, as in an outage. */
  outage: Reply | 'hang up' | undefined
  /** The body of every sign-up received. */
  signUps: unknown[] = []
  /** The real one saves the user in the same database as the API, before answering. */
  saveUser: (id: string) => Promise<unknown> = async () => {}

  get openSessions(): number {
    return this.sessions.size
  }

  override async answer(req: IncomingMessage, body: any): Promise<Reply | undefined> {
    if (this.outage) return this.outage === 'hang up' ? undefined : this.outage
    const { path } = readUrl(req)
    this.calls.push(`${req.method} ${path}`)
    if (path === 'signup') this.signUps.push(body)
    return super.answer(req, body)
  }

  override async signIn(email: string, password: string) {
    const user = this.users.get(email)
    if (user?.refusedWith) return { refusedWith: user.refusedWith }
    if (user && password === (user.password ?? this.password)) return { id: user.id }
    return { refusedWith: 'invalid_credentials' }
  }

  override async createUser(email: string, password: string) {
    if (this.users.has(email)) return undefined
    const id = randomUUID()
    await this.saveUser(id)
    this.users.set(email, { id, password })
    return id
  }

  override isWeak(password: string): boolean {
    return password.length < 10
  }
}
