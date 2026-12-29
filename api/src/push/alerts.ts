import { sql } from 'drizzle-orm'
import { logError, queryRows, withDb, type Db, type DbContext } from '../db/client'
import { readVapidKeys } from './config'
import { removeGonePhones, type Device } from './devices'
import { alertMessage, type Language } from './message'
import { sendPush, vapidHeader, type VapidKeys } from './web-push'

/*
 * The alerts of the open tasks: at once, at 30 s, 60 s and 2 min, and then every 2 min until
 * half an hour. Two senders look for what is due: the object of each merchant, at the exact time,
 * and a cron every minute, for what the object was not told or could not do. Both take each
 * alert with the same conditional update, so it is never sent twice.
 */

export type Alert = {
  id: string
  merchant_id: string
  merchant_name: string
  table_label: string
  kind: 'confirm_session' | 'deliver' | 'bill'
  station: 'kitchen' | 'bar' | null
  /** The last step reached, from 1. Steps that were missed count, but make no alert. */
  notify_count: number
  /** Since the customer began to wait, not since the task was last released. */
  waiting_seconds: number
  phones: Device[]
}

/** Messages per run. Workers Free allows 50 requests and 10 ms of CPU to each one. */
const MAX_MESSAGES = 20
/** For a merchant with more phones than that, which only gets one alert per run. */
const MAX_PHONES = 40
const CONCURRENCY = 5

const AGE = sql`now() - t.open_since`
/** The step a task should have reached by now. */
const STEP = sql`case
  when ${AGE} < interval '30 seconds' then 1
  when ${AGE} < interval '60 seconds' then 2
  when ${AGE} < interval '2 minutes' then 3
  else 3 + floor(extract(epoch from ${AGE}) / 120)::int end`
/** Nothing is counted for a merchant that has no phone to alert. */
const CAN_ALERT = sql`t.status = 'open' and t.open_since > now() - interval '30 minutes'
  and exists (select 1 from orders.staff_devices d where d.merchant_id = t.merchant_id)`

/**
 * Takes the alerts that are due, of one merchant or of all, with the phones that must get them.
 * Managers off shift are included from the step of the 2 minutes. What does not fit in a run
 * stays due for the next one.
 */
export function claimDueAlerts(db: Db, merchantId?: string): Promise<Alert[]> {
  const only = (table: 't' | 'd') =>
    merchantId ? sql`and ${sql.raw(table)}.merchant_id = ${merchantId}` : sql``
  return queryRows<Alert>(
    db,
    sql`
      with due as (
        select t.id, ${STEP} as step from orders.service_tasks t
        where ${CAN_ALERT} and t.notify_count < ${STEP} ${only('t')}
        order by t.notify_count, t.open_since, t.id
        limit (
          select greatest(1, ${MAX_MESSAGES}::int / max(m.phones)) from (
            select count(*) as phones from orders.staff_devices d
            where true ${only('d')} group by d.merchant_id) m)
        for no key update of t skip locked
      ), claimed as (
        update orders.service_tasks t set notify_count = due.step, last_notified_at = now()
        from due, orders.merchants m, orders.table_sessions s, orders.dining_tables d
        where t.id = due.id and m.id = t.merchant_id
          and s.id = t.table_session_id and s.merchant_id = t.merchant_id
          and d.id = s.dining_table_id and d.merchant_id = s.merchant_id
        returning t.id, t.merchant_id, m.name as merchant_name, d.label as table_label,
          t.kind, t.station, t.notify_count,
          floor(extract(epoch from now() - t.created_at))::int as waiting_seconds
      )
      select c.*, (
        select coalesce(jsonb_agg(jsonb_build_object(
            'endpoint', d.endpoint, 'p256dh', d.p256dh, 'auth', d.auth, 'language', d.language)
          order by sm.on_shift_since, d.id), '[]')
        from orders.staff_members sm
        join orders.staff_devices d on d.staff_member_id = sm.id and d.merchant_id = sm.merchant_id
        where sm.merchant_id = c.merchant_id and sm.is_active and sm.role in ('waiter', 'manager')
          and (sm.on_shift_since is not null or (c.notify_count >= 4 and sm.role = 'manager'))
      ) as phones
      from claimed c`,
  )
}

/** Milliseconds until the next alert of a merchant, negative if it is late, or null if none. */
export async function readNextAlert(db: Db, merchantId: string): Promise<number | null> {
  const [next] = await queryRows<{ ms: number | null }>(
    db,
    sql`
      select ceil(extract(epoch from min(n.due_at) - now()) * 1000)::int as ms
      from orders.service_tasks t
      cross join lateral (
        select t.open_since + case t.notify_count
          when 0 then interval '0'
          when 1 then interval '30 seconds'
          when 2 then interval '60 seconds'
          else (t.notify_count - 2) * interval '2 minutes' end as due_at
      ) n
      where ${CAN_ALERT} and t.merchant_id = ${merchantId}
        and n.due_at < t.open_since + interval '30 minutes'`,
  )
  return next?.ms ?? null
}

/** Sends alerts already claimed. Never throws: they are not tried again until the next step. */
export async function sendAlerts(c: DbContext, vapid: VapidKeys, alerts: Alert[]): Promise<void> {
  try {
    const messages = alerts.flatMap((alert) => {
      // Once for each language, not for each phone.
      const written: Partial<Record<Language, string>> = {}
      return alert.phones.slice(0, MAX_PHONES).map((phone) => {
        const message = (written[phone.language] ??= alertMessage(alert, phone.language, c.env.WEB_URL))
        return { alert, message, phone }
      })
    })
    // Before sending at once, so that the messages share it instead of signing one each.
    for (const { phone } of messages) await vapidHeader(vapid, phone.endpoint)

    const gone = new Set<string>()
    const failures: string[] = []
    const queue = messages.values()
    const work = async () => {
      for (const { alert, message, phone } of queue) {
        const result = await sendPush(vapid, phone, message, topicOf(alert.id))
        if (result.outcome === 'gone') gone.add(phone.endpoint)
        if (result.outcome === 'failed') failures.push(result.reason)
      }
    }
    await Promise.all(Array.from({ length: CONCURRENCY }, work))

    if (failures.length > 0) {
      console.error(`Alerts not delivered: ${failures.length} of ${messages.length}`, [
        ...new Set(failures),
      ])
    }
    if (gone.size > 0) await withDb(c, (db) => removeGonePhones(db, [...gone]))
  } catch (err) {
    logError('Alerts not sent', err)
  }
}

/** A topic has at most 32 characters, which is what a UUID has without its dashes. */
const topicOf = (taskId: string) => taskId.replaceAll('-', '')

/**
 * Tells the object of a merchant that a task has become open, once it is saved. The response does
 * not wait for it, and nothing breaks if it fails: the cron finds the task within a minute.
 */
export function announceOpenTask(c: DbContext, merchantId: string): void {
  if (!readVapidKeys(c.env)) return
  const tell = async () => c.env.ALERTS.getByName(merchantId).taskOpened(merchantId)
  c.executionCtx.waitUntil(tell().catch((err) => logError('Alerts not announced', err)))
}

/** The cron. When nothing is due, which is the usual, it costs one query. */
export async function sendMissedAlerts(c: DbContext): Promise<void> {
  const vapid = readVapidKeys(c.env)
  if (!vapid) return
  const alerts = await withDb(c, (db) => claimDueAlerts(db))
  // Their objects did not know, so that they send the next ones on time.
  for (const merchantId of new Set(alerts.map((alert) => alert.merchant_id))) {
    announceOpenTask(c, merchantId)
  }
  await sendAlerts(c, vapid, alerts)
}
