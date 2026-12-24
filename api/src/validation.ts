import type { Context } from 'hono'
import { bodyLimit } from 'hono/body-limit'
import { z } from 'zod'
import { ApiError } from './errors'

/** A UUID in lowercase, as Postgres returns them, so that they can be compared. */
export const id = z.uuid().toLowerCase()

/** Twice the size of the largest valid order, which is the largest request there is. */
export const limitBody = bodyLimit({
  maxSize: 64 * 1024,
  onError: () => {
    throw new ApiError(400, 'invalid_request')
  },
})

export function parse<T extends z.ZodType>(schema: T, input: unknown): z.output<T> {
  const result = schema.safeParse(input)
  if (!result.success) throw new ApiError(400, 'invalid_request')
  return result.data
}

export async function parseBody<T extends z.ZodType>(c: Context, schema: T): Promise<z.output<T>> {
  // The parser's message quotes the body, so it is dropped.
  const body = await c.req.json().catch(() => {
    throw new ApiError(400, 'invalid_request')
  })
  return parse(schema, body)
}
