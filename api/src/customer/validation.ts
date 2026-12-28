import type { Context } from 'hono'
import { z } from 'zod'
import { currency } from '../currency'
import { ApiError } from '../errors'
import { sha256 } from '../hash'
import { id, parse, parseBody, text } from '../validation'

const orderRequest = z.strictObject({
  client_request_id: id,
  expected_total_cents: z.int().min(0),
  /** The one of the menu they have seen. Phones with an old version do not send it. */
  currency: currency.optional(),
  items: z
    .array(
      z.strictObject({
        product_id: id,
        quantity: z.int().min(1).max(20),
        option_ids: z
          .array(id)
          .refine((ids) => new Set(ids).size === ids.length)
          .default([]),
        notes: text(0, 200).nullish().transform((notes) => notes || null),
      }),
    )
    .min(1)
    .max(30),
})

const billRequest = z.strictObject({ payment_method: z.enum(['card', 'cash']) })

export type OrderRequest = z.output<typeof orderRequest>

export function parseQrToken(c: Context): string {
  return parse(id, c.req.param('qr_token'))
}

export function parseOrderRequest(c: Context): Promise<OrderRequest> {
  return parseBody(c, orderRequest)
}

export const parseBillRequest = (c: Context) => parseBody(c, billRequest)

// 32 bytes in unpadded base64url. The last character carries only 4 bits.
const BEARER = /^[Bb]earer ([A-Za-z0-9_-]{42}[AEIMQUYcgkosw048])$/

/** SHA-256 in hex of the phone's token. The token itself is never stored or logged. */
export async function parseTokenHash(c: Context): Promise<string> {
  const token = BEARER.exec(c.req.header('Authorization') ?? '')?.[1]
  if (!token) throw new ApiError(401, 'missing_token')
  return sha256(token)
}
