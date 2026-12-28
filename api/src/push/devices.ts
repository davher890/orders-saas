import { sql } from 'drizzle-orm'
import type { Later, Staff } from '../auth/access'
import { inTransaction, logError, queryRows, withDb, type Db } from '../db/client'
import { ApiError } from '../errors'
import { wait } from '../wait'
import { readVapidKeys } from './config'
import { testMessage } from './message'
import { sendPush, type Phone } from './web-push'

/** Null if alerts are not set up, and then the app does not offer them. */
export const readPublicKey = (env: Env) => ({ public_key: readVapidKeys(env)?.publicKey ?? null })

/** Turns on the alerts of one merchant on this phone. Repeating it updates its keys. */
export function savePhone(db: Db, staff: Staff, { endpoint, p256dh, auth }: Phone): Promise<void> {
  return inTransaction(db, async (tx) => {
    // The two locks make this wait for whoever is taking away the access of this person. In the
    // same order as in manager/staff.ts.
    const member = await queryRows(
      tx,
      sql`
        select id from orders.staff_members
        where id = ${staff.id} and merchant_id = ${staff.merchantId}
          and is_active and role in ('waiter', 'manager')
        for share`,
    )
    if (member.length === 0) throw new ApiError(403, 'forbidden')
    if (staff.keyHash) {
      const access = await queryRows(
        tx,
        sql`
          select id from orders.staff_access
          where key_hash = ${staff.keyHash} and staff_member_id = ${staff.id}
            and merchant_id = ${staff.merchantId} and revoked_at is null
          for share`,
      )
      if (access.length === 0) throw new ApiError(401, 'session_expired')
    }
    await tx.execute(sql`
      insert into orders.staff_devices (merchant_id, staff_member_id, endpoint, p256dh, auth)
      values (${staff.merchantId}, ${staff.id}, ${endpoint}, ${p256dh}, ${auth})
      on conflict (endpoint, merchant_id) do update
        set staff_member_id = excluded.staff_member_id, p256dh = excluded.p256dh,
          auth = excluded.auth, last_seen_at = now()`)
    // Whoever used this phone before gets no more alerts on it, at any merchant. The same person
    // may work for several.
    await tx.execute(sql`
      delete from orders.staff_devices d
      using orders.staff_members other, orders.staff_members me
      where d.endpoint = ${endpoint} and other.id = d.staff_member_id
        and me.id = ${staff.id} and me.merchant_id = ${staff.merchantId} and other.id <> me.id
        and (other.user_id = me.user_id) is not true`)
  })
}

/** Turns them off, only for this merchant. */
export async function removePhone(db: Db, staff: Staff, endpoint: string): Promise<void> {
  await db.execute(sql`
    delete from orders.staff_devices
    where endpoint = ${endpoint} and staff_member_id = ${staff.id}
      and merchant_id = ${staff.merchantId}`)
}

/** For those the push service no longer knows. */
export async function removeGonePhones(db: Db, endpoints: string[]): Promise<void> {
  await db.execute(sql`
    delete from orders.staff_devices where endpoint = any(${sql.param(endpoints)}::text[])`)
}

/** Time to lock the phone, which is what people want to try. */
export const TEST_DELAY_MS = 5000

/** An alert to try it, only for a phone of whoever asks. */
export async function testPhone(
  db: Db,
  staff: Staff,
  env: Env,
  endpoint: string,
): Promise<{ sent: boolean } | Later> {
  const vapid = readVapidKeys(env)
  const [phone] = await queryRows<Phone>(
    db,
    sql`
      select endpoint, p256dh, auth from orders.staff_devices
      where endpoint = ${endpoint} and staff_member_id = ${staff.id}
        and merchant_id = ${staff.merchantId}`,
  )
  if (!vapid || !phone) return { sent: false }
  return async (c) => {
    await wait(TEST_DELAY_MS)
    const message = testMessage(staff.merchantName, env.WEB_URL)
    const result = await sendPush(vapid, phone, message, 'test')
    if (result.outcome === 'failed') console.error(`Test alert not delivered: ${result.reason}`)
    if (result.outcome === 'gone') {
      await withDb(c, (db) => removeGonePhones(db, [endpoint])).catch((err) =>
        logError('Phone not removed', err),
      )
    }
    return { sent: result.outcome === 'sent' }
  }
}
