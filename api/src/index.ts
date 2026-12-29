import { Hono } from 'hono'
import { cors } from 'hono/cors'
import { accountRoutes } from './account/routes'
import { customerRoutes } from './customer/routes'
import { logError } from './db/client'
import { emailRoutes, unsubscribePage } from './emails/routes'
import { ApiError } from './errors'
import { managerRoutes } from './manager/routes'
import { staffRoutes } from './staff/routes'

const app = new Hono<{ Bindings: Env }>()

app.use('*', (c, next) =>
  cors({
    origin: c.env.ALLOWED_ORIGINS.split(','),
    allowMethods: ['GET', 'POST', 'PUT', 'DELETE'],
    allowHeaders: ['Authorization', 'Content-Type', 'X-Merchant-Id'],
    maxAge: 86400,
  })(c, next),
)

// Cloudflare keeps what is public: the menu and the photos. Nothing else may be kept by anybody.
app.use('*', async (c, next) => {
  await next()
  if (!c.res.headers.has('Cache-Control')) c.header('Cache-Control', 'no-store')
})

app.get('/health', (c) => c.json({ status: 'ok' }))
app.route('/v1', customerRoutes)
app.route('/v1', accountRoutes)
app.route('/v1', staffRoutes)
app.route('/v1', managerRoutes)
app.route('/v1', emailRoutes)
app.route('/unsubscribe', unsubscribePage)

app.notFound((c) => c.json({ error: 'not_found' }, 404))

app.onError((err, c) => {
  if (err instanceof ApiError) return c.json({ error: err.code, ...err.data }, err.status)
  logError('Unexpected error', err)
  return c.json({ error: 'internal_error' }, 500)
})

export default app
