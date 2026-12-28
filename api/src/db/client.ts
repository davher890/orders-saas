import { DrizzleQueryError, sql, type SQL } from 'drizzle-orm'
import { drizzle, type NodePgQueryResultHKT } from 'drizzle-orm/node-postgres'
import type { PgDatabase } from 'drizzle-orm/pg-core'
import pg from 'pg'
import { ApiError } from '../errors'
import * as schema from './schema'

/** Either the connection itself or a transaction on it. */
export type Db = PgDatabase<NodePgQueryResultHKT, typeof schema>

/** What a request, the cron and a Durable Object have in common. */
export type DbContext = { env: Env; executionCtx: Pick<ExecutionContext, 'waitUntil'> }

/**
 * Runs `work` with a connection that lives only for this request: Workers cannot share
 * sockets between requests, and Hyperdrive keeps the real pool.
 */
export async function withDb<T>(
  c: DbContext,
  work: (db: Db) => Promise<T>,
): Promise<T> {
  const client = new pg.Client({
    connectionString: c.env.HYPERDRIVE.connectionString,
    connectionTimeoutMillis: 5000,
  })
  let closing = false
  // Without a listener, losing the connection between queries would be an uncaught error.
  client.on('error', (err) => {
    // In Workers, closing the socket ourselves is reported here too.
    if (!closing) logError('Database connection lost', err)
  })

  try {
    await client.connect()
  } catch (err) {
    logError('Database connection failed', err)
    throw new ApiError(503, 'try_again')
  }
  try {
    return await work(drizzle(client, { schema }))
  } catch (err) {
    if (!isTemporary(err)) throw err
    logError('Temporary database error', err)
    throw new ApiError(503, 'try_again')
  } finally {
    closing = true
    c.executionCtx.waitUntil(client.end().catch(() => {}))
  }
}

/**
 * Runs `work` in a transaction. READ COMMITTED gives each statement a fresh snapshot, so a
 * statement that follows a lock sees what the previous holder committed. A lock that is not
 * released soon ends in 503 instead of leaving the phone waiting.
 */
export function inTransaction<T>(db: Db, work: (tx: Db) => Promise<T>): Promise<T> {
  return db.transaction(
    async (tx) => {
      await tx.execute(sql`set local lock_timeout = '3s'`)
      return work(tx)
    },
    { isolationLevel: 'read committed' },
  )
}

/** Runs one SQL statement. Dates arrive as text, and sums as text too: see `isoDate`. */
export async function queryRows<T extends Record<string, unknown>>(
  db: Db,
  query: SQL,
): Promise<T[]> {
  return (await db.execute(query)).rows as T[]
}

/** Turns a timestamptz read by `queryRows` into ISO 8601. */
export function isoDate(value: string): string
export function isoDate(value: string | null): string | null
export function isoDate(value: string | null): string | null {
  return value === null ? null : new Date(value).toISOString()
}

const TEMPORARY_SQLSTATES = new Set([
  '40001', // serialization_failure
  '40P01', // deadlock_detected
  '55P03', // lock_not_available
  '53300', // too_many_connections
  '57P01', // admin_shutdown
  '57P02', // crash_shutdown
  '57P03', // cannot_connect_now
  '58000', // Hyperdrive's own errors, such as an exhausted pool
])

function isTemporary(err: unknown): boolean {
  if (!(err instanceof DrizzleQueryError)) return false
  // A query that failed without an answer from Postgres means the connection broke.
  if (!(err.cause instanceof pg.DatabaseError)) return true
  const code = err.cause.code ?? ''
  return TEMPORARY_SQLSTATES.has(code) || code.startsWith('08')
}

/** Whether a query failed because of this constraint or unique index. */
export function violates(err: unknown, constraint: string): boolean {
  return (
    err instanceof DrizzleQueryError &&
    err.cause instanceof pg.DatabaseError &&
    err.cause.constraint === constraint
  )
}

/**
 * Logs an error without customer data. Drizzle puts the query parameters (token hashes, notes)
 * in its message, and Postgres puts row values in `detail`, so neither is logged.
 */
export function logError(context: string, err: unknown): void {
  const source = err instanceof DrizzleQueryError ? err.cause : err
  const code = source instanceof Error && 'code' in source ? ` [${source.code}]` : ''
  console.error(`${context}${code}:`, source instanceof Error ? source.stack : 'unknown error')
}
