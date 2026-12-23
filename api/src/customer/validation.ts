import type { Context } from 'hono'
import { z } from 'zod'
import { ApiError } from '../errors'

// Lowercase, as Postgres returns them, so that they can be compared.
const id = z.uuid().toLowerCase()

const notes = z
  .string()
  .trim()
  // Counts characters like Postgres does, not UTF-16 units, so an emoji is not counted twice.
  .refine((text) => [...text].length <= 200)
  // Postgres cannot store these.
  .refine((text) => text.isWellFormed() && !text.includes('\0'))
  .transform((text) => text || null)

const orderRequest = z.strictObject({
  client_request_id: id,
  expected_total_cents: z.int().min(0),
  items: z
    .array(
      z.strictObject({
        product_id: id,
        quantity: z.int().min(1).max(20),
        option_ids: z
          .array(id)
          .refine((ids) => new Set(ids).size === ids.length)
          .default([]),
        notes: notes.nullish().transform((text) => text ?? null),
      }),
    )
    .min(1)
    .max(30),
})

export type OrderRequest = z.output<typeof orderRequest>

export function parseQrToken(c: Context): string {
  return parse(id, c.req.param('qr_token'))
}

export async function parseOrderRequest(c: Context): Promise<OrderRequest> {
  // The parser's message quotes the body, so it is dropped.
  const body = await c.req.json().catch(() => {
    throw new ApiError(400, 'invalid_request')
  })
  return parse(orderRequest, body)
}

function parse<T extends z.ZodType>(schema: T, input: unknown): z.output<T> {
  const result = schema.safeParse(input)
  if (!result.success) throw new ApiError(400, 'invalid_request')
  return result.data
}

// 32 bytes in unpadded base64url. The last character carries only 4 bits.
const BEARER = /^[Bb]earer ([A-Za-z0-9_-]{42}[AEIMQUYcgkosw048])$/

/** SHA-256 in hex of the phone's token. The token itself is never stored or logged. */
export async function parseTokenHash(c: Context): Promise<string> {
  const token = BEARER.exec(c.req.header('Authorization') ?? '')?.[1]
  if (!token) throw new ApiError(401, 'missing_token')
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token))
  return Buffer.from(digest).toString('hex')
}
