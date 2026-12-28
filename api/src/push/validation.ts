import type { Context } from 'hono'
import { z } from 'zod'
import { limitPushTest } from '../auth/rate-limit'
import { ApiError } from '../errors'
import { parseBody } from '../validation'
import { LANGUAGES } from './message'
import { isPhoneKey, isPushEndpoint } from './web-push'

// The same as the checks of the table, plus the host.
const endpoint = z.string().max(2000).regex(/^https:\/\/[!-~]+$/).refine(isPushEndpoint)
const endpointRequest = z.strictObject({ endpoint })
const phoneRequest = z.strictObject({
  endpoint,
  p256dh: z.string().regex(/^[\w-]{87}$/),
  auth: z.string().regex(/^[\w-]{22}$/),
  // Apps from before there was a choice do not send it.
  language: z.enum(LANGUAGES).default('es'),
})

export async function parsePhone(c: Context) {
  const phone = await parseBody(c, phoneRequest)
  if (!(await isPhoneKey(phone.p256dh))) throw new ApiError(400, 'invalid_request')
  return phone
}

export const parseEndpoint = async (c: Context) => (await parseBody(c, endpointRequest)).endpoint

export async function parsePushTest(c: Context<{ Bindings: Env }>) {
  const endpoint = await parseEndpoint(c)
  await limitPushTest(c, endpoint)
  return endpoint
}
