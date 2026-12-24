import type { Context } from 'hono'
import { z } from 'zod'
import { id, parse, parseBody } from '../validation'

// Whether the email exists or is well written is for Supabase to say.
const loginRequest = z.strictObject({
  email: z.string().trim().min(1).max(320),
  password: z.string().min(1).max(1000),
})
const refreshRequest = z.strictObject({ refresh_token: z.string().min(1).max(4000) })
const shiftRequest = z.strictObject({ on_shift: z.boolean() })
const closeRequest = z.strictObject({ cancel_item_ids: z.array(id).default([]) })
const itemsRequest = z.strictObject({
  item_ids: z
    .array(id)
    .min(1)
    .max(100)
    .transform((ids) => [...new Set(ids)]),
})

export const parseLogin = (c: Context) => parseBody(c, loginRequest)
export const parseRefresh = (c: Context) => parseBody(c, refreshRequest)
export const parseShift = async (c: Context) => (await parseBody(c, shiftRequest)).on_shift
export const parseItemIds = async (c: Context) => (await parseBody(c, itemsRequest)).item_ids
export const parseId = (c: Context) => parse(id, c.req.param('id'))
export const parseStation = (c: Context) =>
  parse(z.enum(['kitchen', 'bar']), c.req.param('station'))

export async function parseClose(c: Context) {
  const sessionId = parseId(c)
  // The body is optional.
  const isEmpty = (await c.req.text()) === ''
  const { cancel_item_ids } = isEmpty ? { cancel_item_ids: [] } : await parseBody(c, closeRequest)
  return { sessionId, cancelItemIds: cancel_item_ids }
}
