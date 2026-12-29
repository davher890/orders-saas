import { Hono, type Context, type MiddlewareHandler } from 'hono'
import { z } from 'zod'
import { noStore } from '../auth/access'
import { limitEntry } from '../auth/rate-limit'
import { logError, withDb } from '../db/client'
import { ApiError } from '../errors'
import { sha256 } from '../hash'
import { limitBody, parseBody } from '../validation'
import { createLinks, listUnsubscribed, readLink, unsubscribe } from './links'
import { renderPage } from './page'

type Bindings = { Bindings: Env }

const newLinks = z.strictObject({
  emails: z
    .array(z.string().trim().toLowerCase().max(320).pipe(z.email()))
    .min(1)
    .max(100)
    .transform((emails) => [...new Set(emails)]),
})

/** Only whoever prepares a mailing has the key. Without one in the Worker, nobody gets in. */
const requireKey: MiddlewareHandler<Bindings> = async (c, next) => {
  await limitEntry(c)
  const key = c.env.EMAIL_LINKS_KEY
  if (!key) throw new ApiError(503, 'email_links_disabled')
  const sent = /^Bearer (.+)$/.exec(c.req.header('Authorization') ?? '')?.[1]
  // The hashes are compared, so the time it takes says nothing about the key.
  if (!sent || (await sha256(sent)) !== (await sha256(key))) throw new ApiError(401, 'invalid_key')
  await next()
}

/** For whoever prepares a mailing, never for the app. The contract is docs/api-correos.md. */
export const emailRoutes = new Hono<Bindings>()

emailRoutes.post('/internal/email-links', noStore, requireKey, limitBody, async (c) => {
  const { emails } = await parseBody(c, newLinks)
  const { links, unsubscribed } = await withDb(c, (db) => createLinks(db, emails))
  // The page is served by this same Worker, so the link goes to the address that was called.
  const { origin } = new URL(c.req.url)
  return c.json({
    links: links.map(({ email, token }) => ({ email, url: `${origin}/unsubscribe/${token}` })),
    unsubscribed,
  })
})

emailRoutes.get('/internal/email-unsubscribes', noStore, requireKey, async (c) =>
  c.json({ unsubscribed: await withDb(c, listUnsubscribed) }),
)

/** The page that the link of an email opens. It is not part of the app. */
export const unsubscribePage = new Hono<Bindings>()

// app/web/_headers does not reach what the Worker answers.
unsubscribePage.use('*', async (c, next) => {
  await next()
  c.header('Cache-Control', 'no-store')
  c.header('Referrer-Policy', 'no-referrer')
  c.header('X-Content-Type-Options', 'nosniff')
  c.header('X-Robots-Tag', 'noindex, nofollow')
  c.header(
    'Content-Security-Policy',
    "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'",
  )
})

const readTokenHash = async (c: Context<Bindings>) => {
  const token = c.req.param('token') ?? ''
  return /^[A-Za-z0-9_-]{43}$/.test(token) ? sha256(token) : undefined
}

// Opening the link changes nothing: antivirus and mail programs open links by themselves.
unsubscribePage.get('/:token', async (c) => {
  await limitEntry(c)
  const hash = await readTokenHash(c)
  const state = hash && (await withDb(c, (db) => readLink(db, hash)))
  if (!state) return c.html(renderPage('notFound'), 404)
  return c.html(renderPage(state === 'unsubscribed' ? 'done' : 'confirm'))
})

// The body is ignored, so it also works as the one-click List-Unsubscribe of RFC 8058.
unsubscribePage.post('/:token', async (c) => {
  await limitEntry(c)
  const hash = await readTokenHash(c)
  const found = hash !== undefined && (await withDb(c, (db) => unsubscribe(db, hash)))
  return found ? c.html(renderPage('done')) : c.html(renderPage('notFound'), 404)
})

// The notFound of the API would answer in JSON.
unsubscribePage.all('/*', (c) => c.html(renderPage('notFound'), 404))

unsubscribePage.onError((err, c) => {
  if (!(err instanceof ApiError)) logError('Unexpected error', err)
  return c.html(renderPage('tryAgain'), err instanceof ApiError ? err.status : 500)
})
