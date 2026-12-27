import type { Context } from 'hono'
import { z } from 'zod'
import { id, parse, parseBody, parseId } from '../validation'

const shiftRequest = z.strictObject({ on_shift: z.boolean() })
// Zero starts the orders again.
const pauseRequest = z.strictObject({ minutes: z.int().min(0).max(120) })
const moveRequest = z.strictObject({ table_id: id })
const closeRequest = z.strictObject({ cancel_item_ids: z.array(id).default([]) })
const itemsRequest = z.strictObject({
  item_ids: z
    .array(id)
    .min(1)
    .max(100)
    .transform((ids) => [...new Set(ids)]),
})

const cancelRequest = z.strictObject({ item_id: id, remaining: z.int().min(0).max(1000) })

export const parseShift = async (c: Context) => (await parseBody(c, shiftRequest)).on_shift
export const parsePause = async (c: Context) => (await parseBody(c, pauseRequest)).minutes
export const parseItemIds = async (c: Context) => (await parseBody(c, itemsRequest)).item_ids
export const parseCancel = (c: Context) => parseBody(c, cancelRequest)
export const parseStation = (c: Context) =>
  parse(z.enum(['kitchen', 'bar']), c.req.param('station'))

export async function parseMove(c: Context) {
  const sessionId = parseId(c)
  return { sessionId, tableId: (await parseBody(c, moveRequest)).table_id }
}

export async function parseClose(c: Context) {
  const sessionId = parseId(c)
  // The body is optional.
  const isEmpty = (await c.req.text()) === ''
  const { cancel_item_ids } = isEmpty ? { cancel_item_ids: [] } : await parseBody(c, closeRequest)
  return { sessionId, cancelItemIds: cancel_item_ids }
}
