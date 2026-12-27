import { afterEach, expect, it } from 'vitest'
import { answer, refusal, useStaffApi } from './staff-support'
import { merchantId } from './support'

const { as, call, query, seat, tokenOf } = useStaffApi()

const URL = 'https://g.page/r/CabcDEF123/review'
const manage = (method: string, path: string, body?: unknown) =>
  call(method, `/v1/manager${path}`, tokenOf('manager'), body, merchantId(1))
const save = (url: unknown) => manage('PUT', '/merchant/review-url', { google_review_url: url })

afterEach(() => query('update orders.merchants set google_review_url = null'))

it('is offered to the phones of a table that has been closed', async () => {
  expect(answer(await save(` ${URL} `))).toEqual([200, { google_review_url: URL }])
  expect((await manage('GET', '/merchant')).body.google_review_url).toBe(URL)
  const { customer: token, sessionId, itemIds } = await seat([1])
  expect((await call('GET', '/v1/session', token)).status).toBe(200)
  await as('manager', 'POST', `/sessions/${sessionId}/close`, { cancel_item_ids: itemIds })
  expect(answer(await call('GET', '/v1/session', token))).toEqual([
    410,
    { error: 'session_closed', review_url: URL },
  ])
  await save(null)
  expect((await call('GET', '/v1/session', token)).body.review_url).toBeNull()
})

it('is not offered to a table that was rejected', async () => {
  await save(URL)
  const { customer: token, sessionId } = await seat([1], { confirmed: false })
  expect((await as('manager', 'POST', `/sessions/${sessionId}/reject`)).status).toBe(200)
  expect(answer(await call('GET', '/v1/session', token))).toEqual([
    410,
    { error: 'session_closed', review_url: null },
  ])
})

it('must be an address of Google', async () => {
  for (const url of [
    'https://maps.app.goo.gl/abc123',
    'https://share.google/abc',
    'https://search.google.com/local/writereview?placeid=abc',
    'https://www.google.es/maps/place/Bar',
    'https://www.google.co.uk/maps',
  ]) {
    expect((await save(url)).status, url).toBe(200)
  }
  for (const url of [
    '',
    'g.page/r/abc',
    'http://g.page/r/abc',
    'javascript:alert(1)',
    'https://g.page.example.com/r/abc',
    'https://google.com@example.com/',
    'https://notgoogle.com/',
    'https://google.evil.es/',
    `https://g.page/${'x'.repeat(500)}`,
  ]) {
    expect(answer(await save(url)), url).toEqual(refusal(400, 'invalid_request'))
  }
})
