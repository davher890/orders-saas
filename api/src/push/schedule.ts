import { withDb } from '../db/client'
import { claimDueAlerts, readNextAlert, sendAlerts } from './alerts'
import { readVapidKeys } from './config'

/** The part of an object's storage that is used here. */
export type AlarmStorage = Pick<DurableObjectStorage, 'get' | 'put' | 'getAlarm' | 'setAlarm'>
type ObjectContext = {
  env: Env
  executionCtx: Pick<ExecutionContext, 'waitUntil'>
  storage: AlarmStorage
}

const MERCHANT = 'merchant_id'
/** If a task that is due was locked, so that it does not ask without a pause. */
const MIN_WAIT_MS = 1000

/** Only sets the alarm, so that whoever calls does not wait for the messages. */
export async function wake(storage: AlarmStorage, merchantId: string): Promise<void> {
  // An alarm brings no data, so the object has to know whose it is.
  if ((await storage.get(MERCHANT)) !== merchantId) await storage.put(MERCHANT, merchantId)
  await storage.setAlarm(Date.now())
}

/**
 * Sends what is due and sets the alarm for the next alert, if there is one. If the database does
 * not answer it throws, and Cloudflare runs it again up to six times, waiting twice as long
 * each time. After that, the cron takes care.
 */
export async function runAlarm(c: ObjectContext): Promise<void> {
  const vapid = readVapidKeys(c.env)
  const merchantId = await c.storage.get<string>(MERCHANT)
  if (!vapid || !merchantId) return
  const { alerts, next } = await withDb(c, async (db) => ({
    alerts: await claimDueAlerts(db, merchantId),
    next: await readNextAlert(db, merchantId),
  }))
  if (next !== null) {
    const at = Date.now() + Math.max(next, MIN_WAIT_MS)
    // A task that has opened meanwhile has already set an earlier one.
    const current = await c.storage.getAlarm()
    if (current === null || current > at) await c.storage.setAlarm(at)
  }
  await sendAlerts(c, vapid, alerts)
}
