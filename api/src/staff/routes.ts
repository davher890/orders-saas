import { Hono } from 'hono'
import { addStaffRoute, type Role } from '../auth/access'
import { leaveMerchant } from '../manager/staff'
import { readPublicKey, removePhone, savePhone, testPhone } from '../push/devices'
import { parseEndpoint, parsePhone, parsePushTest } from '../push/validation'
import { parseId } from '../validation'
import { cancelItem, markItemsReady, readStationQueue, startItems } from './items'
import {
  closeSession,
  confirmSession,
  moveSession,
  readSession,
  readTables,
  rejectSession,
} from './sessions'
import { pauseOrders } from './pause'
import { endShift, startShift } from './shift'
import { claimTask, completeTask, readTaskList, releaseTask } from './tasks'
import {
  parseCancel,
  parseClose,
  parseItemIds,
  parseMove,
  parsePause,
  parseShift,
  parseStation,
} from './validation'

/** Routes for the staff app. The contract is docs/api-personal.md. */
export const staffRoutes = new Hono<{ Bindings: Env }>()

const everyone: Role[] = ['station', 'waiter', 'manager']
const floor: Role[] = ['waiter', 'manager']

addStaffRoute(staffRoutes, 'GET', '/staff/me', {
  roles: everyone,
  run: ({ staff }) => ({
    id: staff.id,
    name: staff.name,
    role: staff.role,
    merchant_name: staff.merchantName,
    currency: staff.currency,
    on_shift_since: staff.onShiftSince,
  }),
})
addStaffRoute(staffRoutes, 'POST', '/staff/leave', {
  roles: everyone,
  opensTasks: true,
  run: ({ db, staff }) => leaveMerchant(db, staff),
})
addStaffRoute(staffRoutes, 'PUT', '/staff/shift', {
  roles: floor,
  opensTasks: true,
  input: parseShift,
  run: ({ db, staff, input: onShift }) => (onShift ? startShift(db, staff) : endShift(db, staff)),
})

// The kitchen too: it is the first to know that it cannot keep up.
addStaffRoute(staffRoutes, 'PUT', '/staff/orders-pause', {
  roles: everyone,
  input: parsePause,
  run: ({ db, staff, input: minutes }) => pauseOrders(db, staff, minutes),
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
  opensTasks: true,
  input: parseId,
  run: ({ db, staff, input: taskId }) => releaseTask(db, staff, taskId),
})
addStaffRoute(staffRoutes, 'POST', '/staff/tasks/:id/complete', {
  roles: floor,
  input: parseId,
  run: ({ db, staff, input: taskId }) => completeTask(db, staff, taskId),
})

// A tablet at a station gets no alerts.
addStaffRoute(staffRoutes, 'GET', '/staff/push', {
  roles: floor,
  run: ({ env }) => readPublicKey(env),
})
addStaffRoute(staffRoutes, 'PUT', '/staff/push', {
  roles: floor,
  input: parsePhone,
  run: ({ db, staff, input: phone }) => savePhone(db, staff, phone),
})
// Everyone, for whoever has been given another role since.
addStaffRoute(staffRoutes, 'POST', '/staff/push/remove', {
  roles: everyone,
  input: parseEndpoint,
  run: ({ db, staff, input: endpoint }) => removePhone(db, staff, endpoint),
})
addStaffRoute(staffRoutes, 'POST', '/staff/push/test', {
  roles: floor,
  input: parsePushTest,
  run: ({ db, staff, env, input: endpoint }) => testPhone(db, staff, env, endpoint),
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
addStaffRoute(staffRoutes, 'POST', '/staff/sessions/:id/move', {
  roles: floor,
  input: parseMove,
  run: ({ db, staff, input }) => moveSession(db, staff, input.sessionId, input.tableId),
})
addStaffRoute(staffRoutes, 'POST', '/staff/sessions/:id/close', {
  roles: floor,
  input: parseClose,
  run: ({ db, staff, input }) => closeSession(db, staff, input.sessionId, input.cancelItemIds),
})

addStaffRoute(staffRoutes, 'POST', '/staff/items/cancel', {
  roles: floor,
  input: parseCancel,
  run: ({ db, staff, input }) => cancelItem(db, staff, input.item_id, input.remaining),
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
  opensTasks: true,
  input: parseItemIds,
  run: ({ db, staff, input: itemIds }) => markItemsReady(db, staff, itemIds),
})
