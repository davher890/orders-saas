import { Hono } from 'hono'
import { cors } from 'hono/cors'

const app = new Hono<{ Bindings: Env }>()

app.use('*', (c, next) =>
  cors({ origin: c.env.ALLOWED_ORIGINS.split(',') })(c, next),
)

app.get('/health', (c) => c.json({ status: 'ok' }))

app.notFound((c) => c.json({ error: 'not_found' }, 404))

app.onError((err, c) => {
  console.error(err)
  return c.json({ error: 'internal_error' }, 500)
})

export default app
