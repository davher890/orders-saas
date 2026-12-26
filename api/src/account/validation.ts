import type { Context } from 'hono'
import { z } from 'zod'
import { STAFF_KEY } from '../auth/access'
import { sha256 } from '../hash'
import { id, parseBody, text } from '../validation'

export const merchantName = text(1, 80)

// Whether the email exists or is well written is for Supabase to say.
const email = z.string().trim().min(1).max(320)
export const accountName = text(1, 60)

const signUpRequest = z.strictObject({
  email,
  name: accountName,
  password: z.string().refine((value) => {
    const { length } = [...value]
    return length >= 8 && length <= 72
  }),
})
const loginRequest = z.strictObject({ email, password: z.string().min(1).max(1000) })
const refreshRequest = z.strictObject({ refresh_token: z.string().min(1).max(4000) })
const accountRequest = z.strictObject({ name: accountName })
const merchantRequest = z.strictObject({ id, name: merchantName })
// A link that was cut when copying it is one that does not exist, not a malformed request.
const invitationRequest = z.strictObject({ token: z.string().max(1000) })

const codeRequest = z.strictObject({ code: z.string().max(1000) })
const redeemRequest = z.strictObject({ ...codeRequest.shape, key: z.string().regex(STAFF_KEY) })

export const parseSignUp = (c: Context) => parseBody(c, signUpRequest)
export const parseLogin = (c: Context) => parseBody(c, loginRequest)
export const parseRefresh = (c: Context) => parseBody(c, refreshRequest)
export const parseAccountName = async (c: Context) => (await parseBody(c, accountRequest)).name
export const parseNewMerchant = (c: Context) => parseBody(c, merchantRequest)
/** The SHA-256 of the token of an invitation. The token itself goes no further. */
export const parseInvitationHash = async (c: Context) =>
  sha256((await parseBody(c, invitationRequest)).token)

/** Like the token of an invitation, neither the code nor the key go any further. */
export const parseCodeHash = async (c: Context) => sha256((await parseBody(c, codeRequest)).code)
export const parseRedeem = async (c: Context) => {
  const { code, key } = await parseBody(c, redeemRequest)
  return { codeHash: await sha256(code), keyHash: await sha256(key) }
}
