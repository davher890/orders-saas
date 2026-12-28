import {
  createDecipheriv,
  createECDH,
  createPublicKey,
  generateKeyPairSync,
  hkdfSync,
  randomBytes,
  randomUUID,
  verify,
} from 'node:crypto'
import type { Phone } from '../src/push/web-push'

/** Of the phones made by `newPhone`, by their endpoint. */
const secrets = new Map<string, { privateKey: Buffer; auth: Buffer }>()

/** What the browser of a phone gives when it turns the alerts on. */
export function newPhone(host = 'fcm.googleapis.com'): Phone {
  const ecdh = createECDH('prime256v1')
  const publicKey = ecdh.generateKeys()
  const auth = randomBytes(16)
  const endpoint = `https://${host}/fcm/send/${randomUUID()}`
  // Without the zeros it may start with.
  const privateKey = Buffer.concat([Buffer.alloc(32), ecdh.getPrivateKey()]).subarray(-32)
  secrets.set(endpoint, { privateKey, auth })
  return {
    endpoint,
    p256dh: publicKey.toString('base64url'),
    auth: auth.toString('base64url'),
  }
}

/** A new pair for the site. */
export function newVapidKeys() {
  const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' })
  const { x, y, d } = privateKey.export({ format: 'jwk' })
  const point = [Buffer.of(4), Buffer.from(x!, 'base64url'), Buffer.from(y!, 'base64url')]
  return { publicKey: Buffer.concat(point).toString('base64url'), privateKey: d! }
}

/** What a phone does with a message, written apart from the code that encrypts it. */
export function decrypt(body: Buffer, privateKey: Buffer, auth: Buffer): string {
  const salt = body.subarray(0, 16)
  const end = 21 + body.readUInt8(20)
  const serverKey = body.subarray(21, end)
  const ecdh = createECDH('prime256v1')
  ecdh.setPrivateKey(privateKey)
  const info = Buffer.concat([Buffer.from('WebPush: info\0'), ecdh.getPublicKey(), serverKey])
  const secret = Buffer.from(hkdfSync('sha256', ecdh.computeSecret(serverKey), auth, info, 32))
  const derive = (name: string, bytes: number) =>
    Buffer.from(hkdfSync('sha256', secret, salt, `Content-Encoding: ${name}\0`, bytes))
  const decipher = createDecipheriv('aes-128-gcm', derive('aes128gcm', 16), derive('nonce', 12))
  decipher.setAuthTag(body.subarray(-16))
  const padded = Buffer.concat([decipher.update(body.subarray(end, -16)), decipher.final()])
  const mark = padded.lastIndexOf(2)
  if (padded.subarray(mark + 1).some((byte) => byte !== 0)) throw new Error('Wrong padding')
  return padded.subarray(0, mark).toString()
}

/** The claims of an Authorization header, or an error if its signature is not valid. */
export function readVapid(header: string) {
  const [, head, claims, signature, key] =
    /^vapid t=([\w-]+)\.([\w-]+)\.([\w-]+), k=([\w-]+)$/.exec(header)!
  const point = Buffer.from(key!, 'base64url')
  const publicKey = createPublicKey({
    format: 'jwk',
    key: {
      kty: 'EC',
      crv: 'P-256',
      x: point.subarray(1, 33).toString('base64url'),
      y: point.subarray(33).toString('base64url'),
    },
  })
  const valid = verify(
    'sha256',
    Buffer.from(`${head}.${claims}`),
    { key: publicKey, dsaEncoding: 'ieee-p1363' },
    Buffer.from(signature!, 'base64url'),
  )
  if (!valid) throw new Error('Wrong signature')
  const parse = (part: string) => JSON.parse(Buffer.from(part, 'base64url').toString())
  return { head: parse(head!), claims: parse(claims!), key }
}

type Received = { endpoint: string; headers: Headers; init: RequestInit; notification: any }

/**
 * Takes the place of `fetch` for the services of the browsers, which the tests never call. Other
 * addresses, such as the stand-in for Supabase, still work.
 */
export class FakePushService {
  received: Received[] = []
  /** What it answers for an endpoint, if not 201. */
  readonly answers = new Map<string, () => Promise<Response> | Response>()
  private readonly realFetch = globalThis.fetch

  start() {
    globalThis.fetch = async (input, init) => {
      const url = String(input instanceof Request ? input.url : input)
      const secret = secrets.get(url)
      if (!secret) return this.realFetch(input, init)
      const headers = new Headers(init!.headers)
      readVapid(headers.get('Authorization')!)
      const message = decrypt(Buffer.from(init!.body as Uint8Array), secret.privateKey, secret.auth)
      const { notification } = JSON.parse(message)
      this.received.push({ endpoint: url, headers, init: init!, notification })
      return this.answers.get(url)?.() ?? new Response(null, { status: 201 })
    }
  }

  reset() {
    this.received = []
    this.answers.clear()
  }

  stop() {
    globalThis.fetch = this.realFetch
  }
}
