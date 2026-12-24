type Entry = { userId: string; validUntil: number }

/**
 * Remembers which user a validated access token belongs to, so that polling does not call
 * Supabase every time. It lives in the memory of one Worker isolate. Tokens are kept only as
 * their SHA-256, and failures are never kept.
 */
export class TokenCache {
  private readonly entries = new Map<string, Entry>()

  constructor(
    private readonly maxEntries: number,
    private readonly maxAgeMs: number,
  ) {}

  get size(): number {
    return this.entries.size
  }

  async get(token: string): Promise<string | undefined> {
    const key = await sha256(token)
    const entry = this.entries.get(key)
    if (!entry) return undefined
    if (Date.now() < entry.validUntil) return entry.userId
    this.entries.delete(key)
    return undefined
  }

  /** Only for a token Supabase has just issued or accepted: its content is trusted here. */
  async set(token: string, userId: string): Promise<void> {
    const expiresAt = readExpiry(token)
    if (expiresAt === undefined) return
    const key = await sha256(token)
    // Adding it again moves it to the end, so the first one is always the oldest.
    this.entries.delete(key)
    for (const oldest of this.entries.keys()) {
      if (this.entries.size < this.maxEntries) break
      this.entries.delete(oldest)
    }
    const validUntil = Math.min(Date.now() + this.maxAgeMs, expiresAt)
    this.entries.set(key, { userId, validUntil })
  }

  async delete(token: string): Promise<void> {
    this.entries.delete(await sha256(token))
  }
}

/** The `exp` of a JWT in milliseconds. Without one, the token is not cached. */
function readExpiry(token: string): number | undefined {
  try {
    const payload = JSON.parse(Buffer.from(token.split('.')[1] ?? '', 'base64url').toString())
    return typeof payload.exp === 'number' ? payload.exp * 1000 : undefined
  } catch {
    return undefined
  }
}

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Buffer.from(digest).toString('hex')
}
