import { beforeEach, describe, expect, it } from 'vitest'
import { callApi, newToken, useTestDatabase } from './support'

const KEY = 'key-of-the-tests'
const env: Partial<Env> = {}
const { call, query } = useTestDatabase(env)
const LINKS = '/v1/internal/email-links'
const LIST = '/v1/internal/email-unsubscribes'

const create = (...emails: string[]) => call('POST', LINKS, KEY, { emails })
/** The path of a new link for this address. */
const linkFor = async (email: string) => {
  const { body } = await create(email)
  return new URL(body.links[0].url).pathname
}
const unsubscribed = async () =>
  (await call('GET', LIST, KEY)).body.unsubscribed.map((row: { email: string }) => row.email)

beforeEach(async () => {
  Object.assign(env, {
    EMAIL_LINKS_KEY: KEY,
    ENTRY_LIMIT: { limit: async () => ({ success: true }) },
  })
  await query('truncate orders.email_links')
})

describe('the links', () => {
  it('are different for each address, and only their hash is kept', async () => {
    const { status, body } = await create(' Bar@Example.com ', 'bar@example.com', 'two@example.com')
    expect(status).toBe(200)
    expect(body.unsubscribed).toEqual([])
    expect(body.links.map((link: { email: string }) => link.email)).toEqual([
      'bar@example.com',
      'two@example.com',
    ])
    const tokens = body.links.map(({ url }: { url: string }) => {
      expect(url).toMatch(/^http:\/\/localhost\/unsubscribe\/[A-Za-z0-9_-]{43}$/)
      return url.split('/').pop()
    })
    expect(new Set(tokens).size).toBe(2)
    const saved = JSON.stringify(await query('select * from orders.email_links'))
    for (const token of tokens) expect(saved).not.toContain(token)
  })

  it('are refused for whoever has unsubscribed, and given for the rest', async () => {
    await call('POST', await linkFor('no@example.com'))
    const { body } = await create('NO@example.com', 'yes@example.com')
    expect(body.unsubscribed).toEqual(['no@example.com'])
    expect(body.links).toHaveLength(1)
    expect(body.links[0].email).toBe('yes@example.com')
  })

  it('need a list of 1 to 100 valid addresses', async () => {
    const many = Array.from({ length: 101 }, (_, i) => `bar${i}@example.com`)
    for (const emails of [[], ['not an email'], many]) {
      expect((await create(...emails)).status).toBe(400)
    }
    expect((await create(...many.slice(1))).body.links).toHaveLength(100)
  })
})

describe('the key', () => {
  it('is needed by both internal routes', async () => {
    for (const [method, path] of [['POST', LINKS], ['GET', LIST]] as const) {
      const body = method === 'POST' ? { emails: ['bar@example.com'] } : undefined
      for (const key of [undefined, 'another', `${KEY}x`]) {
        const res = await call(method, path, key, body)
        expect([res.status, res.body]).toEqual([401, { error: 'invalid_key' }])
      }
    }
    expect(await query('select 1 from orders.email_links')).toEqual([])
  })

  it('lets nobody in if the Worker has none, and the links already sent still work', async () => {
    const path = await linkFor('bar@example.com')
    for (const missing of [undefined, '']) {
      env.EMAIL_LINKS_KEY = missing
      expect((await call('GET', LIST, 'undefined')).status).toBe(503)
      expect((await call('GET', LIST)).status).toBe(503)
    }
    expect((await call('POST', path)).status).toBe(200)
  })
})

describe('the page', () => {
  it('does not unsubscribe when it is opened, only with the button', async () => {
    const path = await linkFor('bar@example.com')
    const opened = await call('GET', path)
    expect(opened.status).toBe(200)
    expect(opened.body).toContain('<form method="post">')
    expect(opened.body).not.toContain('bar@example.com')
    expect(await unsubscribed()).toEqual([])

    const pressed = await call('POST', path)
    expect(pressed.status).toBe(200)
    expect(pressed.body).toContain('No recibirás más correos')
    expect(await unsubscribed()).toEqual(['bar@example.com'])
  })

  it('accepts the button twice and keeps the first date', async () => {
    const path = await linkFor('bar@example.com')
    await call('POST', path)
    const before = (await call('GET', LIST, KEY)).body
    expect((await call('POST', path)).status).toBe(200)
    expect((await call('GET', LIST, KEY)).body).toEqual(before)
  })

  it('works from any email received, and each address is listed once', async () => {
    const first = await linkFor('bar@example.com')
    const second = await linkFor('bar@example.com')
    await call('POST', first)
    const page = await call('GET', second)
    expect(page.body).not.toContain('<form')
    await call('POST', second)
    expect(await unsubscribed()).toEqual(['bar@example.com'])
  })

  it('says so when the link does not exist or is cut', async () => {
    for (const token of [newToken(), 'short', `${newToken()}/more`]) {
      for (const method of ['GET', 'POST']) {
        const res = await call(method, `/unsubscribe/${token}`)
        expect(res.status).toBe(404)
        expect(res.body).toContain('Este enlace no funciona')
      }
    }
  })

  it('is private, also when it fails', async () => {
    const path = await linkFor('bar@example.com')
    const fine = await call('GET', path)
    env.ENTRY_LIMIT = { limit: async () => ({ success: false }) }
    const limited = await call('POST', path)
    env.ENTRY_LIMIT = { limit: async () => ({ success: true }) }
    const down = await callApi('postgresql://postgres@127.0.0.1:1/none', [], 'POST', path, undefined, undefined, env)
    expect([fine.status, limited.status, down.status]).toEqual([200, 429, 503])
    for (const { headers, body } of [fine, limited, down]) {
      expect(body).toContain('<!DOCTYPE html>')
      expect(headers.get('Cache-Control')).toBe('no-store')
      expect(headers.get('Referrer-Policy')).toBe('no-referrer')
      expect(headers.get('X-Robots-Tag')).toContain('noindex')
      expect(headers.get('Content-Security-Policy')).toContain("default-src 'none'")
    }
    expect(await unsubscribed()).toEqual([])
  })
})
