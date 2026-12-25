import { randomUUID } from 'node:crypto'
import { afterAll, beforeAll, beforeEach, expect } from 'vitest'
import { line, merchantId, newToken, orderBody, qr, useTestDatabase } from './support'
import { SupabaseStub } from './supabase-stub'

/**
 * Staff of supabase/seed.sql, those of the second merchant named `other`. Only `waiter` is on
 * shift. `waiter2` and `otherManager` are the same person.
 */
const STAFF = {
  waiter: { staff: 1, user: 1, merchant: 1 },
  manager: { staff: 2, user: 2, merchant: 1 },
  waiter2: { staff: 3, user: 3, merchant: 1 },
  station: { staff: 4, user: 4, merchant: 1 },
  otherWaiter: { staff: 5, user: 5, merchant: 2 },
  otherStation: { staff: 6, user: 6, merchant: 2 },
  otherManager: { staff: 7, user: 3, merchant: 2 },
}
export type Person = keyof typeof STAFF
export type Role = 'manager' | 'waiter' | 'station'

export const staffId = (who: Person) => `70000000-0000-4000-8000-00000000000${STAFF[who].staff}`
export const userId = (who: Person) => `90000000-0000-4000-8000-00000000000${STAFF[who].user}`
export const merchantOf = (who: Person) => merchantId(STAFF[who].merchant)
export const email = (who: Person) => `user${STAFF[who].user}@example.com`

/** For comparing the status and the body of a response at once. */
export const answer = ({ status, body }: { status: number; body: any }) => [status, body]
export const refusal = (status: number, error: string) => [status, { error }]
export const ISO = expect.stringMatching(/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/)
export const UUID = expect.stringMatching(/^[\da-f]{8}(-[\da-f]{4}){3}-[\da-f]{12}$/)

const PRICES: Record<number, number> = { 1: 220, 4: 200, 9: 700, 16: 300 }

/** The API with its own database and a local stand-in for Supabase Auth. */
export function useStaffApi() {
  const supabase = new SupabaseStub()
  const env: Partial<Env> = {}
  const db = useTestDatabase(env)
  const { call, query, connect } = db
  let tokens: Partial<Record<Person, string>> = {}

  beforeAll(async () => {
    Object.assign(env, await supabase.start())
    supabase.saveUser = (id) => query('insert into auth.users values ($1)', [id])
    for (const who of Object.keys(STAFF) as Person[]) {
      supabase.users.set(email(who), { id: userId(who) })
    }
  })
  beforeEach(() => {
    tokens = {}
    supabase.calls = []
    supabase.outage = undefined
    supabase.autoconfirm = true
    supabase.signUps = []
  })
  afterAll(() => supabase.stop())

  const tokenOf = (who: Person) =>
    (tokens[who] ??= supabase.openSession(userId(who)).access_token)
  /** Calls a staff route, whose path is given without /v1/staff, as one of the staff. */
  const as = (who: Person, method: string, path: string, body?: unknown) =>
    call(method, `/v1/staff${path}`, tokenOf(who), body, merchantOf(who))

  /** Somebody new, signed in and with a name unless it is null, who belongs to no merchant. */
  const newPerson = async (name: string | null = 'Nadie') => {
    const id = randomUUID()
    await query('insert into auth.users values ($1)', [id])
    if (name) await query('insert into orders.accounts values ($1, $2)', [id, name])
    const { access_token: token } = supabase.openSession(id)
    return {
      id,
      token,
      call: (method: string, path: string, body?: unknown, merchant?: string) =>
        call(method, `/v1${path}`, token, body, merchant),
    }
  }

  /**
   * A merchant of its own for the tests that change the menu, the tables or the staff. `manager`
   * and whoever is hired call routes given without /v1, always for this merchant.
   */
  const newMerchant = async (name = 'Bar de prueba') => {
    const merchant = randomUUID()
    const member = async (person: Awaited<ReturnType<typeof newPerson>>) => {
      const [row] = await query(
        'select id from orders.staff_members where user_id = $1 and merchant_id = $2',
        [person.id, merchant],
      )
      return {
        userId: person.id,
        staffId: row!.id as string,
        token: person.token,
        call: (method: string, path: string, body?: unknown) =>
          person.call(method, path, body, merchant),
      }
    }
    const owner = await newPerson('Encargada')
    expect((await owner.call('POST', '/account/merchants', { id: merchant, name })).status).toBe(200)
    return {
      id: merchant,
      manager: await member(owner),
      hire: async (role: Role, { name = 'Personal', onShift = false } = {}) => {
        const person = await newPerson(name)
        await query(
          `insert into orders.staff_members (merchant_id, user_id, display_name, role, on_shift_since)
           values ($1, $2, $3, $4, case when $5 then now() end)`,
          [merchant, person.id, name, role, onShift],
        )
        return member(person)
      },
    }
  }

  /** Sends an order with one unit of each product: 1, 4 are bar and 9, 16 are kitchen. */
  const order = (token: string, products: number[], table = 1) => {
    const total = products.reduce((sum, product) => sum + PRICES[product]!, 0)
    const lines = products.map((product) => line(product))
    return call('POST', `/v1/t/${qr(table)}/orders`, token, orderBody(total, ...lines))
  }

  return {
    ...db,
    supabase,
    env,
    as,
    tokenOf,
    newPerson,
    newMerchant,
    order,

    /** Puts people on shift directly. */
    onShift: (...people: Person[]) =>
      query('update orders.staff_members set on_shift_since = now() where id = any($1)', [
        people.map(staffId),
      ]),

    /** A customer's first order at a table, confirmed by the waiter unless told otherwise. */
    seat: async (products: number[], { table = 1, confirmed = true } = {}) => {
      const customer = newToken()
      const res = await order(customer, products, table)
      expect(res.status).toBe(201)
      const sessionId: string = res.body.view.session.id
      const itemIds: string[] = res.body.view.items.map((item: any) => item.id)
      if (confirmed) {
        expect((await as('waiter', 'POST', `/sessions/${sessionId}/confirm`)).status).toBe(200)
      }
      return { customer, sessionId, itemIds }
    },

    ready: async (...itemIds: string[]) => {
      const res = await as('station', 'POST', '/items/ready', { item_ids: itemIds })
      expect(res.status).toBe(200)
    },

    /** The live tasks, oldest first. */
    tasks: async () => (await as('waiter', 'GET', '/tasks')).body.tasks as any[],

    statuses: async (): Promise<string[]> =>
      (
        await query(`
          select i.status from orders.order_items i join orders.orders o on o.id = i.order_id
          order by o.created_at, i.position`)
      ).map((row) => row.status),

    /**
     * Runs two requests that need the same row, in this order: both are made to wait for it
     * before either can go on.
     */
    race: async <A, B>(
      lock: { table: string; id: string; key?: string },
      first: () => Promise<A>,
      second: () => Promise<B>,
    ): Promise<[A, B]> => {
      const waiting = async (expected: number) => {
        await expect
          .poll(
            async () =>
              (
                await query(`
                  select count(*)::int as n from pg_stat_activity
                  where datname = current_database() and wait_event_type = 'Lock'`)
              )[0].n,
            { interval: 10, timeout: 2000 },
          )
          .toBe(expected)
      }
      const blocker = await connect()
      try {
        await blocker.query('begin')
        await blocker.query(`select 1 from orders.${lock.table} where ${lock.key ?? 'id'} = $1 for update`, [
          lock.id,
        ])
        const one = first()
        await waiting(1)
        const two = second()
        await waiting(2)
        await blocker.query('commit')
        return await Promise.all([one, two])
      } finally {
        await blocker.end()
      }
    },

    /** Rules that no sequence of actions may break. */
    expectConsistent: async () => {
      for (const [rule, violations] of Object.entries(VIOLATIONS)) {
        expect(await query(violations), rule).toEqual([])
      }
    },
  }
}

const ITEMS = `orders.order_items i join orders.orders o on o.id = i.order_id
  join orders.table_sessions s on s.id = o.table_session_id
  left join orders.service_tasks t on t.id = i.delivery_task_id`
const TASKS = 'orders.service_tasks t join orders.table_sessions s on s.id = t.table_session_id'

const VIOLATIONS = {
  'a closed session has nothing left to do': `
    select i.id from ${ITEMS} where s.status = 'closed' and i.status in ('pending', 'preparing', 'ready')
    union all select t.id from ${TASKS} where s.status = 'closed' and t.status in ('open', 'claimed')`,
  'only a pending session asks for confirmation, once': `
    select s.id from orders.table_sessions s where (s.status = 'pending')::int <> (
      select count(*) from orders.service_tasks t where t.table_session_id = s.id
        and t.kind = 'confirm_session' and t.status in ('open', 'claimed'))`,
  'nothing is prepared before the confirmation': `
    select i.id from ${ITEMS} where s.opened_at is null and i.status in ('preparing', 'ready', 'served')`,
  'a ready item is in a live delivery of its table and station': `
    select i.id from ${ITEMS} where i.status = 'ready' and (t.status in ('open', 'claimed')
      and t.table_session_id = s.id and t.station = i.station) is not true`,
  'a live delivery has something to deliver': `
    select t.id from ${TASKS} where t.kind = 'deliver' and t.status in ('open', 'claimed')
      and not exists (select 1 from orders.order_items i
        where i.delivery_task_id = t.id and i.status = 'ready')`,
  'the items of a finished delivery are served, and no others': `
    select i.id from ${ITEMS} where (i.status = 'served') <> coalesce(t.status = 'done', false)`,
  'nobody off shift holds a task': `
    select t.id from ${TASKS} join orders.staff_members sm on sm.id = t.claimed_by
    where t.status = 'claimed' and sm.on_shift_since is null`,
}
