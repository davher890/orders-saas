import type { Context } from 'hono'
import { bodyLimit } from 'hono/body-limit'
import { z } from 'zod'
import { ApiError } from './errors'

/** A UUID in lowercase, as Postgres returns them, so that they can be compared. */
export const id = z.uuid().toLowerCase()

/**
 * Text without the spaces around it. It counts characters like Postgres does, not UTF-16 units,
 * so an emoji is not counted twice.
 */
export const text = (min: number, max: number) =>
  z
    .string()
    .trim()
    .refine((value) => {
      const { length } = [...value]
      return length >= min && length <= max
    })
    // Postgres cannot store these.
    .refine((value) => value.isWellFormed() && !value.includes('\0'))

const limitBodyTo = (kilobytes: number) =>
  bodyLimit({
    maxSize: kilobytes * 1024,
    onError: () => {
      throw new ApiError(400, 'invalid_request')
    },
  })

/** Twice the size of the largest valid order. */
export const limitBody = limitBodyTo(64)
/** For a product, which can have 300 options. */
export const limitLargeBody = limitBodyTo(256)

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

export const parseId = (c: Context) => parse(id, c.req.param('id'))
