/*
 * Web Push with WebCrypto: RFC 8291 (encryption), RFC 8188 (aes128gcm) and RFC 8292 (VAPID).
 * Endpoints, keys and messages are never logged: an endpoint is enough to bother a phone.
 */

/** What the browser of a phone gives to reach it. The two keys are in base64url. */
export type Phone = { endpoint: string; p256dh: string; auth: string }
/** The pair that identifies this site, in base64url, and who to contact about it. */
export type VapidKeys = { publicKey: string; privateKey: string; subject: string }

export type PushResult =
  | { outcome: 'sent' }
  /** The phone has turned the alerts off, or the browser has replaced its endpoint. */
  | { outcome: 'gone' }
  /** The reason is safe to log. */
  | { outcome: 'failed'; reason: string }

// The second one is given by some versions of Chrome.
const PUSH_HOSTS = ['fcm.googleapis.com', 'jmt17.google.com']
const PUSH_DOMAINS = ['.push.apple.com', '.push.services.mozilla.com', '.notify.windows.com']

/** Only the services of the browsers: anything else could be used to send requests anywhere. */
export function isPushEndpoint(endpoint: string): boolean {
  const url = URL.parse(endpoint)
  return (
    url !== null &&
    url.protocol === 'https:' &&
    // Empty for the default port, even if it was written.
    url.port === '' &&
    url.username === '' &&
    url.password === '' &&
    (PUSH_HOSTS.includes(url.hostname) ||
      PUSH_DOMAINS.some((domain) => url.hostname.endsWith(domain)))
  )
}

const TIMEOUT_MS = 5000
/** Seconds the service keeps it for a phone it cannot reach: until the next repeat. */
const TTL = 120

/** Sends one message. Never throws. `topic` replaces a message still waiting for the phone. */
export async function sendPush(
  vapid: VapidKeys,
  phone: Phone,
  message: string,
  topic: string,
): Promise<PushResult> {
  try {
    if (!isPushEndpoint(phone.endpoint)) return { outcome: 'failed', reason: 'unknown host' }
    const res = await fetch(phone.endpoint, {
      method: 'POST',
      headers: {
        Authorization: await vapidHeader(vapid, phone.endpoint),
        'Content-Encoding': 'aes128gcm',
        'Content-Type': 'application/octet-stream',
        TTL: String(TTL),
        Topic: topic,
        Urgency: 'high',
      },
      body: await encrypt(message, phone),
      // A redirect could lead to any address.
      redirect: 'manual',
      signal: AbortSignal.timeout(TIMEOUT_MS),
    })
    // Frees the connection: only six can be open at once.
    await res.body?.cancel()
    if (res.ok) return { outcome: 'sent' }
    if (res.status === 404 || res.status === 410) return { outcome: 'gone' }
    return { outcome: 'failed', reason: String(res.status) }
  } catch (err) {
    // Not its message, which may quote the endpoint.
    return { outcome: 'failed', reason: err instanceof Error ? err.name : 'unknown error' }
  }
}

const HOUR_MS = 60 * 60 * 1000
const tokens = new Map<string, { header: string; renewAt: number }>()

/** Proves who sends it. One serves for every phone of a service, so it is kept for hours. */
export async function vapidHeader(
  { publicKey, privateKey, subject }: VapidKeys,
  endpoint: string,
): Promise<string> {
  const audience = new URL(endpoint).origin
  const cacheKey = `${publicKey} ${audience}`
  const cached = tokens.get(cacheKey)
  if (cached && cached.renewAt > Date.now()) return cached.header

  const point = decode(publicKey)
  const key = await crypto.subtle.importKey(
    'jwk',
    {
      kty: 'EC',
      crv: 'P-256',
      d: privateKey,
      x: encode(point.subarray(1, 33)),
      y: encode(point.subarray(33)),
    },
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  )
  // Services refuse more than 24 hours.
  const claims = { aud: audience, exp: Math.floor((Date.now() + 12 * HOUR_MS) / 1000), sub: subject }
  const unsigned = [{ typ: 'JWT', alg: 'ES256' }, claims]
    .map((part) => encode(utf8(JSON.stringify(part))))
    .join('.')
  const signature = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    key,
    utf8(unsigned),
  )
  const header = `vapid t=${unsigned}.${encode(signature)}, k=${publicKey}`
  // A service has several hosts, but this must not grow without end.
  if (tokens.size >= 50) tokens.clear()
  tokens.set(cacheKey, { header, renewAt: Date.now() + 11 * HOUR_MS })
  return header
}

const RECORD_SIZE = 4096

/** The body for one phone. `fixed` is only for the example of the RFC. */
export async function encrypt(
  message: string,
  { p256dh, auth }: Pick<Phone, 'p256dh' | 'auth'>,
  fixed?: { keys: CryptoKeyPair; salt: Uint8Array },
): Promise<Uint8Array> {
  const phoneKey = decode(p256dh)
  const { publicKey, privateKey } =
    fixed?.keys ??
    ((await crypto.subtle.generateKey(ECDH, false, ['deriveBits'])) as CryptoKeyPair)
  const salt = fixed?.salt ?? crypto.getRandomValues(new Uint8Array(16))
  const ourKey = new Uint8Array(
    (await crypto.subtle.exportKey('raw', publicKey)) as ArrayBuffer,
  )
  const shared = await crypto.subtle.deriveBits(
    // The types of Workers call it `$public`, but at run time it has the standard name.
    { name: 'ECDH', public: await importPhoneKey(phoneKey) } as unknown as SubtleCryptoDeriveKeyAlgorithm,
    privateKey,
    256,
  )
  const secret = await hkdf(
    shared,
    decode(auth),
    Buffer.concat([utf8('WebPush: info\0'), phoneKey, ourKey]),
    32,
  )
  const contentKey = await hkdf(secret, salt, utf8('Content-Encoding: aes128gcm\0'), 16)
  const nonce = await hkdf(secret, salt, utf8('Content-Encoding: nonce\0'), 12)

  const aes = await crypto.subtle.importKey('raw', contentKey, 'AES-GCM', false, ['encrypt'])
  // The 2 marks the last record, and there is only one.
  const record = Buffer.concat([utf8(message), Uint8Array.of(2)])
  if (record.length + 16 > RECORD_SIZE) throw new RangeError('Message too long')
  const encrypted = await crypto.subtle.encrypt({ name: 'AES-GCM', iv: nonce }, aes, record)

  const header = Buffer.alloc(5)
  header.writeUInt32BE(RECORD_SIZE)
  header.writeUInt8(ourKey.length, 4)
  return Buffer.concat([salt, header, ourKey, new Uint8Array(encrypted)])
}

/** Whether it is a point of the curve, which its length does not tell. */
export async function isPhoneKey(p256dh: string): Promise<boolean> {
  return importPhoneKey(decode(p256dh)).then(
    () => true,
    () => false,
  )
}

const ECDH = { name: 'ECDH', namedCurve: 'P-256' }

const importPhoneKey = (raw: Uint8Array) => crypto.subtle.importKey('raw', raw, ECDH, false, [])

async function hkdf(
  secret: ArrayBuffer,
  salt: Uint8Array,
  info: Uint8Array,
  bytes: number,
): Promise<ArrayBuffer> {
  const key = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveBits'])
  return crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info }, key, bytes * 8)
}

const utf8 = (text: string) => new TextEncoder().encode(text)
const decode = (text: string): Uint8Array => Buffer.from(text, 'base64url')
const encode = (bytes: ArrayBuffer | Uint8Array) =>
  Buffer.from(bytes as ArrayBuffer).toString('base64url')
