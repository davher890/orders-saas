import { sql } from 'drizzle-orm'
import { isoDate, queryRows, type Db } from '../db/client'
import { sha256 } from '../hash'

/**
 * One new link code for each address, except for those that have unsubscribed. The codes are
 * only seen here: the database keeps their hash.
 */
export async function createLinks(db: Db, emails: string[]) {
  const links = await Promise.all(
    emails.map(async (email) => {
      const token = Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString('base64url')
      return { email, token, hash: await sha256(token) }
    }),
  )
  const created = await queryRows<{ token_hash: string }>(
    db,
    sql`
      insert into orders.email_links (token_hash, email)
      select x.token_hash, x.email
      from unnest(
        ${sql.param(links.map(({ hash }) => hash))}::text[],
        ${sql.param(emails)}::text[]
      ) as x (token_hash, email)
      where not exists (
        select 1 from orders.email_links l
        where l.email = x.email and l.unsubscribed_at is not null
      )
      returning token_hash`,
  )
  const saved = new Set(created.map(({ token_hash }) => token_hash))
  return {
    links: links.filter(({ hash }) => saved.has(hash)).map(({ email, token }) => ({ email, token })),
    unsubscribed: links.filter(({ hash }) => !saved.has(hash)).map(({ email }) => email),
  }
}

/** Every address that must not be written to again. */
export async function listUnsubscribed(db: Db) {
  const rows = await queryRows<{ email: string; unsubscribed_at: string }>(
    db,
    sql`
      select email, min(unsubscribed_at) as unsubscribed_at from orders.email_links
      where unsubscribed_at is not null
      group by email order by 2, 1`,
  )
  return rows.map((row) => ({ email: row.email, unsubscribed_at: isoDate(row.unsubscribed_at) }))
}

export type LinkState = 'subscribed' | 'unsubscribed'

/** Undefined if there is no such link. */
export async function readLink(db: Db, tokenHash: string): Promise<LinkState | undefined> {
  const [link] = await queryRows<{ unsubscribed: boolean }>(
    db,
    sql`
      select exists (
        select 1 from orders.email_links o
        where o.email = l.email and o.unsubscribed_at is not null
      ) as unsubscribed
      from orders.email_links l where l.token_hash = ${tokenHash}`,
  )
  return link && (link.unsubscribed ? 'unsubscribed' : 'subscribed')
}

/** False if there is no such link. Repeating it keeps the first date. */
export async function unsubscribe(db: Db, tokenHash: string): Promise<boolean> {
  const rows = await queryRows(
    db,
    sql`
      update orders.email_links set unsubscribed_at = coalesce(unsubscribed_at, now())
      where token_hash = ${tokenHash} returning 1`,
  )
  return rows.length > 0
}
