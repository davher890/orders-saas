import { Hono } from 'hono'
import { cors } from 'hono/cors'
import { customerRoutes } from './customer/routes'
import { logError } from './db/client'
import { ApiError } from './errors'
import { staffRoutes } from './staff/routes'

const app = new Hono<{ Bindings: Env }>()

app.use('*', (c, next) =>
  cors({
    origin: c.env.ALLOWED_ORIGINS.split(','),
    allowMethods: ['GET', 'POST', 'PUT'],
    allowHeaders: ['Authorization', 'Content-Type'],
    maxAge: 86400,
  })(c, next),
)

app.get('/health', (c) => c.json({ status: 'ok' }))
app.route('/v1', customerRoutes)
app.route('/v1', staffRoutes)

app.notFound((c) => c.json({ error: 'not_found' }, 404))

app.onError((err, c) => {
  if (err instanceof ApiError) return c.json({ error: err.code, ...err.data }, err.status)
  logError('Unexpected error', err)
  return c.json({ error: 'internal_error' }, 500)
})

export default app
