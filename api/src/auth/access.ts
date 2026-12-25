import { sql } from 'drizzle-orm'
import type { Context, Hono, MiddlewareHandler } from 'hono'
import { isoDate, queryRows, withDb, type Db } from '../db/client'
import { ApiError } from '../errors'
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
  onShiftSince: string | null
  /** The database clock when the request started. */
  now: string
}
/** Somebody on the staff, who may not be the one making the request. */
export type StaffRef = Pick<Staff, 'id' | 'merchantId'>

type AppContext = Context<{ Bindings: Env }>
type App = Hono<{ Bindings: Env }>
type Method = 'GET' | 'POST' | 'PUT' | 'DELETE'
/** The body of the 200 response, or nothing for a 204. */
type Result = object | void

type Route<Input, Caller> = {
  /** Reads and validates the request. It runs after the token check and before the database. */
  input?: (c: AppContext) => Input | Promise<Input>
  run: (request: { db: Db; input: Input } & Caller) => Promise<Result> | Result
}
export type StaffRoute<Input> = Route<Input, { staff: Staff }> & {
  /** Who may call it. */
  roles: readonly Role[]
  /** For the only request that can be larger than the others. */
  largeBody?: boolean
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
  { roles, largeBody, input, run }: StaffRoute<Input>,
): void {
  app.on(method, path, noStore, largeBody ? limitLargeBody : limitBody, async (c) => {
    const userId = await authenticate(c.env, parseAccessToken(c))
    const merchantId = parse(id, c.req.header('X-Merchant-Id'))
    const parsed = (await input?.(c)) as Input
    const result = await withDb(c, async (db) => {
      const staff = await findStaff(db, userId, merchantId)
      if (!roles.includes(staff.role)) throw new ApiError(403, 'forbidden')
      return run({ db, staff, input: parsed })
    })
    return send(c, result)
  })
}

/**
 * Adds a route for anybody signed in, who may not belong to any merchant. It only knows who the
 * user is, so it must never read or change the data of a merchant on that alone.
 */
export function addAccountRoute<Input = undefined>(
  app: App,
  method: Method,
  path: string,
  { input, run }: Route<Input, { userId: string }>,
): void {
  app.on(method, path, noStore, limitBody, async (c) => {
    const userId = await authenticate(c.env, parseAccessToken(c))
    const parsed = (await input?.(c)) as Input
    return send(c, await withDb(c, async (db) => run({ db, userId, input: parsed })))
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

/** Read on every request, so that deactivating someone or changing their role is immediate. */
async function findStaff(db: Db, userId: string, merchantId: string): Promise<Staff> {
  const [found] = await queryRows<{
    id: string
    merchant_id: string
    role: Role
    display_name: string
    on_shift_since: string | null
    merchant_name: string
    now: string
  }>(
    db,
    sql`
      select sm.id, sm.merchant_id, sm.role, sm.display_name, sm.on_shift_since,
        m.name as merchant_name, now() as now
      from orders.staff_members sm join orders.merchants m on m.id = sm.merchant_id
      where sm.user_id = ${userId} and sm.merchant_id = ${merchantId} and sm.is_active`,
  )
  // The same for a merchant that does not exist.
  if (!found) throw new ApiError(403, 'not_staff')
  return {
    id: found.id,
    merchantId: found.merchant_id,
    role: found.role,
    name: found.display_name,
    merchantName: found.merchant_name,
    onShiftSince: isoDate(found.on_shift_since),
    now: isoDate(found.now),
  }
}
