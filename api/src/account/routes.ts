import { Hono, type Context } from 'hono'
import { addAccountRoute, noStore, parseAccessToken, readKeyHash } from '../auth/access'
import { limitEntry, limitSignIn, limitSignUp } from '../auth/rate-limit'
import { refreshSession, signIn, signOut, signUp, type Session } from '../auth/supabase-auth'
import { logError, withDb } from '../db/client'
import { acceptInvitation, lookUpInvitation } from '../manager/invitations'
import { endAccess, lookUpAccess, readAccountOfKey, redeemAccess } from '../manager/staff-access'
import { readVapidKeys } from '../push/config'
import { limitBody } from '../validation'
import { createMerchant, NO_NAME, readAccount, saveName, type Account } from './account'
import {
  parseAccountName,
  parseCodeHash,
  parseInvitationHash,
  parseLogin,
  parseNewMerchant,
  parseRedeem,
  parseRefresh,
  parseSignUp,
} from './validation'

/** Routes to sign in and to choose a merchant. The contract is docs/api-panel.md. */
export const accountRoutes = new Hono<{ Bindings: Env }>()

// The only seven routes of the staff app for somebody who is not signed in. Signing out is one of
// them because only Supabase can say whether that token still has a session to end.
accountRoutes.post('/auth/sign-up', noStore, limitBody, async (c) => {
  const { email, name, password } = await parseSignUp(c)
  await limitSignUp(c)
  const session = await signUp(c.env, email, password)
  // The account exists from here on, so this must not look like a failed sign-up. Without a name,
  // the app asks for it again.
  const account = await withDb(c, (db) => saveName(db, session.userId, name)).catch((err) => {
    logError('The name of a new account was not saved', err)
    return NO_NAME
  })
  return sendSession(c, session, account)
})

accountRoutes.post('/auth/login', noStore, limitBody, async (c) => {
  const { email, password } = await parseLogin(c)
  await limitSignIn(c, email)
  const session = await signIn(c.env, email, password)
  try {
    return sendSession(c, session, await withDb(c, (db) => readAccount(db, session.userId)))
  } catch (err) {
    // Do not leave behind a session that nobody received.
    c.executionCtx.waitUntil(signOut(c.env, session.accessToken).catch(() => {}))
    throw err
  }
})

accountRoutes.post('/auth/refresh', noStore, limitBody, async (c) => {
  const { refresh_token } = await parseRefresh(c)
  const session = await refreshSession(c.env, refresh_token)
  return sendSession(c, session, await withDb(c, (db) => readAccount(db, session.userId)))
})

accountRoutes.post('/auth/logout', noStore, async (c) => {
  const keyHash = await readKeyHash(c)
  if (keyHash) await withDb(c, (db) => endAccess(db, keyHash))
  else await signOut(c.env, parseAccessToken(c))
  return c.body(null, 204)
})

accountRoutes.post('/invitations/lookup', noStore, limitBody, async (c) => {
  const tokenHash = await parseInvitationHash(c)
  await limitEntry(c)
  return c.json(await withDb(c, (db) => lookUpInvitation(db, tokenHash)))
})

accountRoutes.post('/access/lookup', noStore, limitBody, async (c) => {
  const codeHash = await parseCodeHash(c)
  await limitEntry(c)
  const access = await withDb(c, (db) => lookUpAccess(db, codeHash))
  // For an iPhone, where they only work in the installed app: the code must be used there.
  return c.json({ ...access, has_alerts: readVapidKeys(c.env) !== undefined })
})

accountRoutes.post('/access/redeem', noStore, limitBody, async (c) => {
  const input = await parseRedeem(c)
  await limitEntry(c)
  return c.json({ account: await withDb(c, (db) => redeemAccess(db, input)) })
})

const sendSession = (c: Context, session: Session, account: Account) =>
  c.json({
    access_token: session.accessToken,
    refresh_token: session.refreshToken,
    expires_in: session.expiresIn,
    account,
  })

addAccountRoute(accountRoutes, 'GET', '/account', {
  run: ({ db, userId }) => readAccount(db, userId),
  runWithKey: ({ db, keyHash }) => readAccountOfKey(db, keyHash),
})
addAccountRoute(accountRoutes, 'PUT', '/account', {
  input: parseAccountName,
  run: ({ db, userId, input: name }) => saveName(db, userId, name),
})
addAccountRoute(accountRoutes, 'POST', '/account/merchants', {
  input: parseNewMerchant,
  run: ({ db, userId, input: merchant }) => createMerchant(db, userId, merchant),
})
addAccountRoute(accountRoutes, 'POST', '/invitations/accept', {
  input: parseInvitationHash,
  run: ({ db, userId, input: tokenHash }) => acceptInvitation(db, userId, tokenHash),
})
