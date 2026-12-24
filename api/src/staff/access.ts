import { sql } from 'drizzle-orm'
import type { Context, Hono } from 'hono'
import { isoDate, queryRows, withDb, type Db } from '../db/client'
import { ApiError } from '../errors'
import { limitBody } from '../validation'
import { authenticate } from './supabase-auth'

export type Role = 'manager' | 'waiter' | 'station'

/** Who is making the request. The merchant and the role come only from here. */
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

type AppContext = Context<{ Bindings: Env }>
type StaffRoute<Input> = {
  /** Who may call it. */
  roles: readonly Role[]
  /** Reads and validates the request. It runs after the token check and before the database. */
  input?: (c: AppContext) => Input | Promise<Input>
  /** Does the work and returns the body of the 200 response. */
  run: (request: { db: Db; staff: Staff; input: Input }) => Promise<object> | object
}

/**
 * Adds a route for signed-in staff. Every staff route must be added with this: it is the only
 * way to get a `Staff`, and no route can work without one. A test checks that none skips it.
 */
export function addStaffRoute<Input = undefined>(
  app: Hono<{ Bindings: Env }>,
  method: 'GET' | 'POST' | 'PUT',
  path: string,
  { roles, input, run }: StaffRoute<Input>,
): void {
  app.on(method, path, limitBody, async (c) => {
    const userId = await authenticate(c.env, parseAccessToken(c))
    const parsed = (await input?.(c)) as Input
    const body = await withDb(c, async (db) => {
      const staff = await findStaff(db, userId)
      if (!roles.includes(staff.role)) throw new ApiError(403, 'forbidden')
      return run({ db, staff, input: parsed })
    })
    return c.json(body)
  })
}

// Three base64url parts. Anything else is refused without asking Supabase.
const BEARER = /^[Bb]earer ([\w-]+\.[\w-]+\.[\w-]+)$/

export function parseAccessToken(c: AppContext): string {
  const token = BEARER.exec(c.req.header('Authorization') ?? '')?.[1]
  if (!token) throw new ApiError(401, 'session_expired')
  return token
}

/** Read on every request, so that deactivating someone or changing their role is immediate. */
export async function findStaff(db: Db, userId: string): Promise<Staff> {
  const [found, another] = await queryRows<{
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
      where sm.user_id = ${userId} and sm.is_active
      order by sm.id limit 2`,
  )
  if (!found) throw new ApiError(403, 'not_staff')
  // Nothing says which one is meant, and guessing would act on the wrong merchant.
  if (another) throw new ApiError(409, 'multiple_merchants')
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
