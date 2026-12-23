import { describe, expect, it } from 'vitest'
import app from '../src/index'

const env = { ALLOWED_ORIGINS: 'http://localhost:8080' }

describe('api', () => {
  it('reports that it is healthy', async () => {
    const res = await app.request('/health', {}, env)
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'ok' })
  })

  it('returns JSON for unknown routes', async () => {
    const res = await app.request('/missing', {}, env)
    expect(res.status).toBe(404)
    expect(await res.json()).toEqual({ error: 'not_found' })
  })

  it('allows only configured origins', async () => {
    const allowed = await app.request('/health', { headers: { Origin: 'http://localhost:8080' } }, env)
    expect(allowed.headers.get('Access-Control-Allow-Origin')).toBe('http://localhost:8080')
    const other = await app.request('/health', { headers: { Origin: 'https://evil.example' } }, env)
    expect(other.headers.get('Access-Control-Allow-Origin')).toBeNull()
  })
})
