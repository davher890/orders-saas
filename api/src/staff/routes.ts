import { Hono, type Context } from 'hono'
import { withDb } from '../db/client'
import { limitBody } from '../validation'
import { addStaffRoute, findStaff, parseAccessToken, type Role, type Staff } from './access'
import { markItemsReady, readStationQueue, startItems } from './items'
import {
  closeSession,
  confirmSession,
  readSession,
  readTables,
  rejectSession,
} from './sessions'
import { endShift, startShift } from './shift'
import { refreshSession, signIn, signOut, type Session } from './supabase-auth'
import { claimTask, completeTask, readTaskList, releaseTask } from './tasks'
import {
  parseClose,
  parseId,
  parseItemIds,
  parseLogin,
  parseRefresh,
  parseShift,
  parseStation,
} from './validation'

/** Routes for the staff app. The contract is docs/api-personal.md. */
export const staffRoutes = new Hono<{ Bindings: Env }>()

staffRoutes.use('/staff/*', async (c, next) => {
  c.header('Cache-Control', 'no-store')
  await next()
})

// The only three routes without a staff member: the first two are how to become one, and a
// person who has been deactivated must still be able to sign out.
staffRoutes.post('/staff/login', limitBody, async (c) => {
  const { email, password } = await parseLogin(c)
  const session = await signIn(c.env, email, password)
  try {
    return await sendSession(c, session)
  } catch (err) {
    // Do not leave behind a session that nobody received.
    c.executionCtx.waitUntil(signOut(c.env, session.accessToken).catch(() => {}))
    throw err
  }
})

staffRoutes.post('/staff/refresh', limitBody, async (c) => {
  const { refresh_token } = await parseRefresh(c)
  return sendSession(c, await refreshSession(c.env, refresh_token))
})

staffRoutes.post('/staff/logout', async (c) => {
  await signOut(c.env, parseAccessToken(c))
  return c.body(null, 204)
})

async function sendSession(c: Context<{ Bindings: Env }>, session: Session) {
  const staff = await withDb(c, (db) => findStaff(db, session.userId))
  return c.json({
    access_token: session.accessToken,
    refresh_token: session.refreshToken,
    expires_in: session.expiresIn,
    staff: toStaffMember(staff),
  })
}

const toStaffMember = (staff: Staff) => ({
  id: staff.id,
  name: staff.name,
  role: staff.role,
  merchant_name: staff.merchantName,
  on_shift_since: staff.onShiftSince,
})

const everyone: Role[] = ['station', 'waiter', 'manager']
const floor: Role[] = ['waiter', 'manager']

addStaffRoute(staffRoutes, 'GET', '/staff/me', {
  roles: everyone,
  run: ({ staff }) => toStaffMember(staff),
})
addStaffRoute(staffRoutes, 'PUT', '/staff/shift', {
  roles: floor,
  input: parseShift,
  run: ({ db, staff, input: onShift }) => (onShift ? startShift(db, staff) : endShift(db, staff)),
})

addStaffRoute(staffRoutes, 'GET', '/staff/tasks', {
  roles: floor,
  run: ({ db, staff }) => readTaskList(db, staff),
})
addStaffRoute(staffRoutes, 'POST', '/staff/tasks/:id/claim', {
  roles: floor,
  input: parseId,
  run: ({ db, staff, input: taskId }) => claimTask(db, staff, taskId),
})
addStaffRoute(staffRoutes, 'POST', '/staff/tasks/:id/release', {
  roles: floor,
  input: parseId,
  run: ({ db, staff, input: taskId }) => releaseTask(db, staff, taskId),
})
addStaffRoute(staffRoutes, 'POST', '/staff/tasks/:id/complete', {
  roles: floor,
  input: parseId,
  run: ({ db, staff, input: taskId }) => completeTask(db, staff, taskId),
})

addStaffRoute(staffRoutes, 'GET', '/staff/tables', {
  roles: floor,
  run: ({ db, staff }) => readTables(db, staff),
})
addStaffRoute(staffRoutes, 'GET', '/staff/sessions/:id', {
  roles: floor,
  input: parseId,
  run: ({ db, staff, input: sessionId }) => readSession(db, staff, sessionId),
})
addStaffRoute(staffRoutes, 'POST', '/staff/sessions/:id/confirm', {
  roles: floor,
  input: parseId,
  run: ({ db, staff, input: sessionId }) => confirmSession(db, staff, sessionId),
})
addStaffRoute(staffRoutes, 'POST', '/staff/sessions/:id/reject', {
  roles: floor,
  input: parseId,
  run: ({ db, staff, input: sessionId }) => rejectSession(db, staff, sessionId),
})
addStaffRoute(staffRoutes, 'POST', '/staff/sessions/:id/close', {
  roles: floor,
  input: parseClose,
  run: ({ db, staff, input }) => closeSession(db, staff, input.sessionId, input.cancelItemIds),
})

// A waiter only gets the bar: these check the station too.
addStaffRoute(staffRoutes, 'GET', '/staff/stations/:station/items', {
  roles: everyone,
  input: parseStation,
  run: ({ db, staff, input: station }) => readStationQueue(db, staff, station),
})
addStaffRoute(staffRoutes, 'POST', '/staff/items/start', {
  roles: everyone,
  input: parseItemIds,
  run: ({ db, staff, input: itemIds }) => startItems(db, staff, itemIds),
})
addStaffRoute(staffRoutes, 'POST', '/staff/items/ready', {
  roles: everyone,
  input: parseItemIds,
  run: ({ db, staff, input: itemIds }) => markItemsReady(db, staff, itemIds),
})
