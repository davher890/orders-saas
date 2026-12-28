import { sql } from 'drizzle-orm'
import type { Context, Hono, MiddlewareHandler } from 'hono'
import type { Currency } from '../currency'
import { isoDate, queryRows, withDb, type Db, type DbContext } from '../db/client'
import { ApiError } from '../errors'
import { sha256 } from '../hash'
import { announceOpenTask } from '../push/alerts'
import { id, limitBody, limitLargeBody, parse } from '../validation'
import { authenticate } from './supabase-auth'

export type Role = 'manager' | 'waiter' | 'station'

/** Who is making the request. The merchant has been checked and the role comes only from here. */
export type Staff = {
  id: string
  merchantId: string
  role: Role
  name: string
  merchantName: string
  /** To show amounts. Whatever depends on it when saving must read it again with a lock. */
  currency: Currency
  onShiftSince: string | null
  /** Until when the customers cannot order from their phones, or null if they can. */
  ordersPausedUntil: string | null
  /** The database clock when the request started. */
  now: string
  /** The hash of the key of their phone, or null for somebody with an account. */
  keyHash: string | null
}
/** Somebody on the staff, who may not be the one making the request. */
export type StaffRef = Pick<Staff, 'id' | 'merchantId'>

/** Somebody with an account, or the phone of somebody without one. */
type Caller = { userId: string } | { keyHash: string }

type AppContext = Context<{ Bindings: Env }>
type App = Hono<{ Bindings: Env }>
type Method = 'GET' | 'POST' | 'PUT' | 'DELETE'
/** The body of the 200 response, or nothing for a 204. */
type Result = object | void
/**
 * What is left to do once the connection to the database has been closed. It goes on until the end
 * even if the phone is locked and drops the request.
 */
export type Later = (c: DbContext) => Promise<Result>

type Route<Input, Who> = {
  /** Reads and validates the request. It runs after the token check and before the database. */
  input?: (c: AppContext) => Input | Promise<Input>
  run: (request: { db: Db; input: Input } & Who) => Promise<Result> | Result
}
export type StaffRoute<Input> = Omit<Route<Input, unknown>, 'run'> & {
  run: (request: { db: Db; input: Input; staff: Staff; env: Env }) =>
    | Promise<Result | Later>
    | Result
    | Later
  /** Who may call it. */
  roles: readonly Role[]
  /** For the only request that can be larger than the others. */
  largeBody?: boolean
  /** If it can leave a task open, for the alerts to be sent at once. */
  opensTasks?: boolean
}

export const noStore: MiddlewareHandler = async (c, next) => {
  c.header('Cache-Control', 'no-store')
  await next()
}

/**
 * Adds a route for the staff of the merchant in X-Merchant-Id. Every route under /staff and
 * /manager must be added with this: it is the only way to get a `Staff`, and no route can work
 * without one. A test checks that none skips it.
 */
export function addStaffRoute<Input = undefined>(
  app: App,
  method: Method,
  path: string,
  { roles, largeBody, opensTasks, input, run }: StaffRoute<Input>,
): void {
  app.on(method, path, noStore, largeBody ? limitLargeBody : limitBody, async (c) => {
    const caller = await identify(c)
    const merchantId = parse(id, c.req.header('X-Merchant-Id'))
    const parsed = (await input?.(c)) as Input
    const result = await withDb(c, async (db) => {
      const staff = await findStaff(db, caller, merchantId)
      if (!roles.includes(staff.role)) throw new ApiError(403, 'forbidden')
      return run({ db, staff, env: c.env, input: parsed })
    })
    if (opensTasks) announceOpenTask(c, merchantId)
    if (typeof result !== 'function') return send(c, result)
    const work = (result as Later)(c)
    c.executionCtx.waitUntil(work.catch(() => {}))
    return send(c, await work)
  })
}

/**
 * Adds a route for anybody signed in, who may not belong to any merchant. It only knows who the
 * user is, so it must never read or change the data of a merchant on that alone. The phone of
 * somebody without an account can only call it if there is a `runWithKey`.
 */
export function addAccountRoute<Input = undefined>(
  app: App,
  method: Method,
  path: string,
  {
    input,
    run,
    runWithKey,
  }: Route<Input, { userId: string }> & {
    runWithKey?: (request: { db: Db; keyHash: string }) => Promise<Result>
  },
): void {
  app.on(method, path, noStore, limitBody, async (c) => {
    const caller = await identify(c)
    if ('keyHash' in caller) {
      if (!runWithKey) throw new ApiError(403, 'account_required')
      return send(c, await withDb(c, (db) => runWithKey({ db, keyHash: caller.keyHash })))
    }
    const parsed = (await input?.(c)) as Input
    return send(
      c,
      await withDb(c, async (db) => run({ db, userId: caller.userId, input: parsed })),
    )
  })
}

const send = (c: AppContext, result: Result) => (result ? c.json(result) : c.body(null, 204))

// Three base64url parts. Anything else is refused without asking Supabase.
const BEARER = /^[Bb]earer ([\w-]+\.[\w-]+\.[\w-]+)$/

export function parseAccessToken(c: AppContext): string {
  const token = BEARER.exec(c.req.header('Authorization') ?? '')?.[1]
  if (!token) throw new ApiError(401, 'session_expired')
  return token
}

/** What the phone of somebody without an account sends. It made it up itself. */
export const STAFF_KEY = /^qr_[\w-]{43}$/

/** The hash of the key of a phone, if that is what the request brings. */
export async function readKeyHash(c: AppContext): Promise<string | undefined> {
  const token = /^[Bb]earer (.+)$/.exec(c.req.header('Authorization') ?? '')?.[1]
  return token && STAFF_KEY.test(token) ? sha256(token) : undefined
}

/** A key is not checked here: that needs the database. Whoever uses it must do it. */
async function identify(c: AppContext): Promise<Caller> {
  const keyHash = await readKeyHash(c)
  return keyHash ? { keyHash } : { userId: await authenticate(c.env, parseAccessToken(c)) }
}

/** Read on every request, so that deactivating someone or changing their role is immediate. */
async function findStaff(db: Db, caller: Caller, merchantId: string): Promise<Staff> {
  const [found] = await queryRows<{
    id: string
    merchant_id: string
    role: Role
    display_name: string
    on_shift_since: string | null
    merchant_name: string
    currency: Currency
    orders_paused_until: string | null
    now: string
  }>(
    db,
    sql`
      select sm.id, sm.merchant_id, sm.role, sm.display_name, sm.on_shift_since,
        m.name as merchant_name, m.currency, now() as now,
        case when m.orders_paused_until > now() then m.orders_paused_until end
          as orders_paused_until
      from orders.staff_members sm join orders.merchants m on m.id = sm.merchant_id
      where sm.is_active and ${
        'userId' in caller
          ? sql`sm.user_id = ${caller.userId} and sm.merchant_id = ${merchantId}`
          : sql`sm.id = (select a.staff_member_id from orders.staff_access a
              where a.key_hash = ${caller.keyHash} and a.revoked_at is null)`
      }`,
  )
  // The phone has been left out. It has nowhere else to go, so its session is over.
  if (!found && 'keyHash' in caller) throw new ApiError(401, 'session_expired')
  // The same for a merchant that does not exist.
  if (!found || found.merchant_id !== merchantId) throw new ApiError(403, 'not_staff')
  return {
    id: found.id,
    merchantId: found.merchant_id,
    role: found.role,
    name: found.display_name,
    merchantName: found.merchant_name,
    currency: found.currency,
    onShiftSince: isoDate(found.on_shift_since),
    ordersPausedUntil: isoDate(found.orders_paused_until),
    now: isoDate(found.now),
    keyHash: 'keyHash' in caller ? caller.keyHash : null,
  }
}
