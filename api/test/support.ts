import { execFileSync } from 'node:child_process'
import { randomBytes, randomUUID } from 'node:crypto'
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import pg from 'pg'
import { afterAll, beforeAll, beforeEach } from 'vitest'
import type { DbContext } from '../src/db/client'
import app from '../src/index'

const REPO = join(import.meta.dirname, '../..')
const ORIGIN = 'http://localhost:8080'

/** Fixed ids from supabase/seed.sql. */
const seedId = (table: string, n: number) =>
  `${table}0000000-0000-4000-8000-${String(n).padStart(12, '0')}`
export const merchantId = (n: number) => seedId('1', n)
export const tableId = (n: number) => seedId('2', n)
export const sectionId = (n: number) => seedId('3', n)
export const productId = (n: number) => seedId('4', n)
export const optionId = (n: number) => seedId('6', n)
/** Tables 1 to 3 belong to merchant 1; table 4 to merchant 2, which has nobody on shift. */
export const qr = (n: number) => seedId('a', n)

export const newToken = () => randomBytes(32).toString('base64url')

/** One order line. */
export const line = (product: number, quantity = 1, options: number[] = [], notes?: string) => ({
  product_id: productId(product),
  quantity,
  option_ids: options.map(optionId),
  ...(notes === undefined ? {} : { notes }),
})

export const orderBody = (total: number, ...items: ReturnType<typeof line>[]) => ({
  client_request_id: randomUUID(),
  expected_total_cents: total,
  items,
})

/**
 * Gives the test file its own database in the local development cluster, with the same
 * structure and seed as orders_dev, and drops it at the end. orders_dev is never touched.
 * `env` adds bindings to every call; it is read each time, so it can be filled in later.
 */
export function useTestDatabase(env: Partial<Env> = {}) {
  const name = `orders_test_${randomUUID().replaceAll('-', '')}`
  const pending: Promise<unknown>[] = []
  let url = ''
  let db: pg.Client
  const read = (path: string) => readFileSync(join(REPO, path), 'utf8')

  beforeAll(async () => {
    const devUrl = execFileSync(join(REPO, 'scripts/dev-db.sh'), ['url'], { encoding: 'utf8' })
    url = devUrl.trim().replace(/[^/]+$/, name)
    await asAdmin(url, `create database ${name}`)
    db = new pg.Client({ connectionString: url })
    await db.connect()
    await db.query(read('scripts/dev-db/local_auth_stub.sql'))
    for (const file of readdirSync(join(REPO, 'supabase/migrations')).sort()) {
      await db.query(read(`supabase/migrations/${file}`))
    }
  })

  beforeEach(async () => {
    await db.query('truncate orders.table_sessions cascade')
    await db.query(read('supabase/seed.sql'))
    await db.query('update orders.merchants set orders_paused_until = null')
  })

  afterAll(async () => {
    await Promise.all(pending)
    await db?.end()
    if (url) await asAdmin(url, `drop database if exists ${name}`)
  })

  return {
    /** Runs SQL directly, to prepare or inspect data. */
    query: async (text: string, values?: unknown[]) => (await db.query(text, values)).rows,
    /** A second connection, for tests that need an open transaction. */
    connect: async () => {
      const client = new pg.Client({ connectionString: url })
      await client.connect()
      return client
    },
    /** Sends a request to the API as a browser would. `merchant` is for the staff routes. */
    call: (method: string, path: string, token?: string, body?: unknown, merchant?: string) =>
      callApi(url, pending, method, path, token, body, env, merchant),
    /** What has been given to `waitUntil`. */
    pending,
    /** What the cron and the Durable Objects are given. */
    context: (): DbContext => context(url, pending, env),
  }
}

const NO_LIMIT: RateLimit = { limit: async () => ({ success: true }) }

const context = (databaseUrl: string, pending: Promise<unknown>[], env: Partial<Env>) => ({
  env: {
    ALLOWED_ORIGINS: ORIGIN,
    WEB_URL: ORIGIN,
    VAPID_SUBJECT: 'https://carta.example',
    SIGN_IN_LIMIT: NO_LIMIT,
    ENTRY_LIMIT: NO_LIMIT,
    HYPERDRIVE: { connectionString: databaseUrl },
    ...env,
  } as Env,
  executionCtx: {
    waitUntil: (promise: Promise<unknown>) => pending.push(promise),
    passThroughOnException: () => {},
  } as unknown as ExecutionContext,
})

export async function callApi(
  databaseUrl: string,
  pending: Promise<unknown>[],
  method: string,
  path: string,
  token?: string,
  body?: unknown,
  env: Partial<Env> = {},
  merchant?: string,
) {
  const { env: bindings, executionCtx } = context(databaseUrl, pending, env)
  const res = await app.request(
    path,
    {
      method,
      headers: {
        Origin: ORIGIN,
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        ...(merchant === undefined ? {} : { 'X-Merchant-Id': merchant }),
      },
      body: body === undefined || typeof body === 'string' ? body : JSON.stringify(body),
    },
    bindings,
    executionCtx,
  )
  if (res.headers.get('Content-Type') === 'image/jpeg') {
    const body = Buffer.from(await res.arrayBuffer()) as any
    return { status: res.status, headers: res.headers, body }
  }
  const text = await res.text()
  if (res.headers.get('Content-Type')?.startsWith('text/html')) {
    return { status: res.status, headers: res.headers, body: text as any }
  }
  return {
    status: res.status,
    headers: res.headers,
    body: (text === '' ? undefined : JSON.parse(text)) as any,
  }
}

async function asAdmin(databaseUrl: string, statement: string) {
  const client = new pg.Client({ connectionString: databaseUrl.replace(/[^/]+$/, 'postgres') })
  try {
    await client.connect()
  } catch (cause) {
    throw new Error('The local database is not running. Start it with: scripts/dev-db.sh start', {
      cause,
    })
  }
  await client.query(statement)
  await client.end()
}
