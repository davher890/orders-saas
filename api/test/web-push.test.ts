import { afterAll, afterEach, beforeAll, describe, expect, it, vi } from 'vitest'
import { encrypt, isPushEndpoint, sendPush, vapidHeader } from '../src/push/web-push'
import { decrypt, FakePushService, newPhone, newVapidKeys, readVapid } from './push-support'

const service = new FakePushService()
beforeAll(() => service.start())
afterEach(() => service.reset())
afterAll(() => service.stop())

const vapid = { ...newVapidKeys(), subject: 'https://carta.example' }
const bytes = (text: string) => Buffer.from(text, 'base64url')

describe('encryption', () => {
  // RFC 8291, appendix A.
  const EXAMPLE = {
    text: 'When I grow up, I want to be a watermelon',
    ourPublic:
      'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8',
    ourPrivate: 'yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw',
    phonePublic:
      'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4',
    phonePrivate: 'q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94',
    auth: 'BTBZMqHH6r4Tts7J_aSIgg',
    salt: 'DGv6ra1nlYgDCS1FRnbzlw',
    body: 'DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN',
  }

  it('gives the same as the example of the RFC', async () => {
    const point = bytes(EXAMPLE.ourPublic)
    const jwk = {
      kty: 'EC',
      crv: 'P-256',
      x: point.subarray(1, 33).toString('base64url'),
      y: point.subarray(33).toString('base64url'),
    }
    const algorithm = { name: 'ECDH', namedCurve: 'P-256' }
    const keys = {
      publicKey: await crypto.subtle.importKey('jwk', jwk, algorithm, true, []),
      privateKey: await crypto.subtle.importKey(
        'jwk',
        { ...jwk, d: EXAMPLE.ourPrivate },
        algorithm,
        false,
        ['deriveBits'],
      ),
    } as CryptoKeyPair
    const phone = { p256dh: EXAMPLE.phonePublic, auth: EXAMPLE.auth }
    const body = await encrypt(EXAMPLE.text, phone, { keys, salt: bytes(EXAMPLE.salt) })
    expect(Buffer.from(body).toString('base64url')).toBe(EXAMPLE.body)
    expect(decrypt(Buffer.from(body), bytes(EXAMPLE.phonePrivate), bytes(EXAMPLE.auth))).toBe(
      EXAMPLE.text,
    )
  })

  it('uses another key and another salt for each message', async () => {
    const phone = newPhone()
    const [one, two] = await Promise.all([encrypt('x', phone), encrypt('x', phone)])
    expect(Buffer.from(one.subarray(0, 16))).not.toEqual(Buffer.from(two.subarray(0, 16)))
    expect(Buffer.from(one.subarray(21, 86))).not.toEqual(Buffer.from(two.subarray(21, 86)))
  })
})

describe('the signature', () => {
  it('is valid, for that service, for less than a day, and is kept', async () => {
    const { endpoint } = newPhone('web.push.apple.com')
    const header = await vapidHeader(vapid, endpoint)
    const { head, claims, key } = readVapid(header)
    expect(head).toEqual({ typ: 'JWT', alg: 'ES256' })
    expect(claims).toMatchObject({
      aud: 'https://web.push.apple.com',
      sub: 'https://carta.example',
    })
    const hours = (claims.exp - Date.now() / 1000) / 3600
    expect(hours).toBeGreaterThan(11)
    expect(hours).toBeLessThan(24)
    expect(key).toBe(vapid.publicKey)

    expect(await vapidHeader(vapid, newPhone('web.push.apple.com').endpoint)).toBe(header)
    expect(await vapidHeader(vapid, newPhone().endpoint)).not.toBe(header)
    const other = { ...vapid, ...newVapidKeys() }
    expect(readVapid(await vapidHeader(other, endpoint)).key).toBe(other.publicKey)
  })
})

describe('the hosts', () => {
  it.each([
    'https://fcm.googleapis.com/fcm/send/abc',
    'https://fcm.googleapis.com:443/wp/abc',
    'https://jmt17.google.com/fcm/send/abc',
    'https://web.push.apple.com/abc',
    'https://updates.push.services.mozilla.com/wpush/v2/abc',
    'https://wns2-par02p.notify.windows.com/w/?token=abc',
  ])('allows %s', (endpoint) => expect(isPushEndpoint(endpoint)).toBe(true))

  it.each([
    'http://fcm.googleapis.com/x',
    'https://fcm.googleapis.com:8443/x',
    'https://user@fcm.googleapis.com/x',
    'https://:pass@fcm.googleapis.com/x',
    'https://fcm.googleapis.com.evil.example/x',
    'https://fcm.googleapis.com@evil.example/x',
    'https://evil.example\\@fcm.googleapis.com/x',
    'https://other.googleapis.com/x',
    'https://push.apple.com.evil.example/x',
    'https://evilpush.apple.com/x',
    'https://notify.windows.com/x',
    'https://localhost/x',
    'https://127.0.0.1/x',
    'https://[::1]/x',
    'not a url',
  ])('refuses %s', (endpoint) => expect(isPushEndpoint(endpoint)).toBe(false))
})

describe('sending', () => {
  const send = (phone: ReturnType<typeof newPhone>) => sendPush(vapid, phone, '{}', 'abc')
  const answerWith = (phone: { endpoint: string }, status: number, headers = {}) =>
    service.answers.set(phone.endpoint, () => new Response(null, { status, headers }))

  it('is urgent, short-lived and replaces what is waiting', async () => {
    const phone = newPhone()
    expect(await send(phone)).toEqual({ outcome: 'sent' })
    const [{ headers, init }] = service.received as [any]
    expect(Object.fromEntries(headers)).toMatchObject({
      'content-encoding': 'aes128gcm',
      topic: 'abc',
      ttl: '120',
      urgency: 'high',
    })
    expect(init.redirect).toBe('manual')
    expect(init.signal).toBeInstanceOf(AbortSignal)
  })

  it('tells a phone that is gone from a failure, and never throws', async () => {
    const phone = newPhone()
    for (const status of [404, 410]) {
      answerWith(phone, status)
      expect(await send(phone)).toEqual({ outcome: 'gone' })
    }
    for (const status of [302, 403, 429, 500]) {
      answerWith(phone, status, { Location: 'https://evil.example' })
      expect(await send(phone)).toEqual({ outcome: 'failed', reason: String(status) })
    }
    service.answers.set(phone.endpoint, () => Promise.reject(new TypeError(phone.endpoint)))
    expect(await send(phone)).toEqual({ outcome: 'failed', reason: 'TypeError' })
    const received = service.received.length
    expect((await send({ ...phone, endpoint: 'https://evil.example/x' })).outcome).toBe('failed')
    expect((await send({ ...phone, p256dh: 'A'.repeat(87) })).outcome).toBe('failed')
    expect(service.received).toHaveLength(received)
  })

  it('gives up on a service that does not answer', async () => {
    const timeout = vi.spyOn(AbortSignal, 'timeout').mockReturnValue(AbortSignal.abort())
    const phone = newPhone()
    service.answers.set(phone.endpoint, () => {
      throw AbortSignal.abort().reason
    })
    expect((await send(phone)).outcome).toBe('failed')
    expect(timeout).toHaveBeenCalledWith(5000)
    timeout.mockRestore()
  })
})
