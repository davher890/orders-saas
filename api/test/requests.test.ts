import { afterAll, beforeEach, describe, expect, it, vi } from 'vitest'
import app from '../src/index'
import { callApi, line, newToken, optionId, orderBody, qr } from './support'

// Nothing listens here: a request that gets past validation fails with 503.
const NO_DATABASE = 'postgresql://nobody:unused@127.0.0.1:1/none'
const pending: Promise<unknown>[] = []
const call = (method: string, path: string, token?: string, body?: unknown) =>
  callApi(NO_DATABASE, pending, method, path, token, body)
const send = (body: unknown) => call('POST', `/v1/t/${qr(1)}/orders`, newToken(), body)

const log = vi.spyOn(console, 'error').mockImplementation(() => {})
beforeEach(() => log.mockClear())
afterAll(() => log.mockRestore())

describe('validation', () => {
  const valid = orderBody(200, line(4))
  const withItem = (change: object) => ({ ...valid, items: [{ ...line(4), ...change }] })

  it.each<[string, unknown]>([
    ['no body', undefined],
    ['malformed JSON', '{"items": "Sin hielo'],
    ['null', 'null'],
    ['unknown field', { ...valid, merchant_id: qr(1) }],
    ['unknown field in an item', withItem({ unit_price_cents: 1 })],
    ['request id that is not a UUID', { ...valid, client_request_id: 'abc' }],
    ['missing total', { ...valid, expected_total_cents: undefined }],
    ['negative total', { ...valid, expected_total_cents: -1 }],
    ['decimal total', { ...valid, expected_total_cents: 1.5 }],
    ['total as text', { ...valid, expected_total_cents: '200' }],
    ['no items', { ...valid, items: [] }],
    ['31 items', { ...valid, items: Array(31).fill(line(4)) }],
    ['quantity 0', withItem({ quantity: 0 })],
    ['quantity 21', withItem({ quantity: 21 })],
    ['decimal quantity', withItem({ quantity: 1.5 })],
    ['product id that is not a UUID', withItem({ product_id: "' or 1=1 --" })],
    ['repeated option', withItem({ option_ids: [optionId(1), optionId(1)] })],
    ['notes of 201 characters', withItem({ notes: 'a'.repeat(201) })],
    ['notes with a null character', withItem({ notes: 'a\0b' })],
    ['notes with half a character', withItem({ notes: '\ud83e' })],
    ['body too large', withItem({ notes: ' '.repeat(65 * 1024) })],
  ])('rejects %s', async (_name, body) => {
    const res = await send(body)
    expect([res.status, res.body]).toEqual([400, { error: 'invalid_request' }])
    expect(log).not.toHaveBeenCalled()
  })

  it.each<[string, unknown]>([
    ['30 items', { ...valid, items: Array(30).fill(line(4)) }],
    ['quantity 20', withItem({ quantity: 20 })],
    ['notes of 200 emoji', withItem({ notes: '🧂'.repeat(200) })],
    ['null notes', withItem({ notes: null })],
    ['no optional fields', withItem({ notes: undefined, option_ids: undefined })],
    ['uppercase ids', JSON.stringify(valid).toUpperCase().replace(/"[A-Z_]+"/g, (k) => k.toLowerCase())],
  ])('accepts %s', async (_name, body) => {
    expect((await send(body)).status).toBe(503)
  })

  it('rejects a table code that is not a UUID', async () => {
    for (const [method, action] of [['GET', 'menu'], ['POST', 'orders'], ['POST', 'join']] as const) {
      const body = action === 'orders' ? valid : undefined
      const res = await call(method, `/v1/t/abc/${action}`, newToken(), body)
      expect([res.status, res.body]).toEqual([400, { error: 'invalid_request' }])
    }
  })

  it.each([undefined, 'short', 'a'.repeat(44), `${'a'.repeat(42)}+`, `${'a'.repeat(42)}B`])(
    'requires a well-formed token: %s',
    async (token) => {
      for (const res of [
        await call('GET', '/v1/session', token),
        await call('POST', `/v1/t/${qr(1)}/join`, token),
        await call('POST', `/v1/t/${qr(1)}/orders`, token, valid),
      ]) {
        expect([res.status, res.body]).toEqual([401, { error: 'missing_token' }])
      }
    },
  )
})

describe('failures', () => {
  it('returns 503 without a database, reveals nothing and still reports health', async () => {
    const token = newToken()
    const res = await call('GET', '/v1/session', token)
    expect([res.status, res.body]).toEqual([503, { error: 'try_again' }])
    expect(res.headers.get('Access-Control-Allow-Origin')).toBe('http://localhost:8080')
    expect(JSON.stringify(log.mock.calls)).toContain('ECONNREFUSED')
    expect(JSON.stringify(log.mock.calls)).not.toContain(token)
    expect((await call('GET', '/health')).status).toBe(200)
  })
})

describe('CORS', () => {
  const preflight = (origin: string) =>
    app.request(
      `/v1/t/${qr(1)}/orders`,
      {
        method: 'OPTIONS',
        headers: {
          Origin: origin,
          'Access-Control-Request-Method': 'POST',
          'Access-Control-Request-Headers': 'authorization,content-type,x-merchant-id',
        },
      },
      { ALLOWED_ORIGINS: 'http://localhost:8080,https://carta.example' },
    )

  it('answers the preflight of allowed origins', async () => {
    for (const origin of ['http://localhost:8080', 'https://carta.example']) {
      const res = await preflight(origin)
      expect(res.status).toBe(204)
      expect(res.headers.get('Access-Control-Allow-Origin')).toBe(origin)
      expect(res.headers.get('Access-Control-Allow-Methods')).toBe('GET,POST,PUT,DELETE')
      expect(res.headers.get('Access-Control-Allow-Headers')).toBe(
        'Authorization,Content-Type,X-Merchant-Id',
      )
    }
    const other = await preflight('https://evil.example')
    expect(other.headers.get('Access-Control-Allow-Origin')).toBeNull()
  })

  it('lets the browser read error responses', async () => {
    const res = await call('GET', '/v1/session')
    expect(res.status).toBe(401)
    expect(res.headers.get('Access-Control-Allow-Origin')).toBe('http://localhost:8080')
    expect(res.headers.get('Vary')).toContain('Origin')
  })
})
