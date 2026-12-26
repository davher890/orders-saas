import { sql } from 'drizzle-orm'
import type { Role, Staff, StaffRef } from '../auth/access'
import { inTransaction, isoDate, queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { releaseClaimedTasks } from '../staff/shift'
import { asManager, lockMerchant } from './lock'

type StaffChange = { role: Role; isActive: boolean }

export async function readStaffList(db: Db, staff: Staff) {
  return { staff: await findStaffEntries(db, staff) }
}

/**
 * Adds somebody without an account. The app generates the id, so that a retry does not add the
 * person twice.
 */
export function addStaff(
  db: Db,
  staff: Staff,
  { id, name, role }: { id: string; name: string; role: Role },
) {
  return asManager(db, staff, async (tx) => {
    await tx.execute(sql`
      insert into orders.staff_members (id, merchant_id, display_name, role)
      values (${id}, ${staff.merchantId}, ${name}, ${role}) on conflict (id) do nothing`)
    const [entry] = await findStaffEntries(tx, staff, id)
    if (!entry || entry.access === null) throw new ApiError(409, 'request_conflict')
    return entry
  })
}

/** Without those whose account has been deleted: nothing can be done with them. */
async function findStaffEntries(db: Db, staff: Staff, memberId?: string) {
  const rows = await queryRows<{
    id: string
    name: string
    role: Role
    is_active: boolean
    on_shift_since: string | null
    claimed_tasks: number
    /** Null for somebody with an account, who does not need a code. */
    access: 'none' | 'pending' | 'active' | null
  }>(
    db,
    sql`
      select sm.id, sm.display_name as name, sm.role, sm.is_active, sm.on_shift_since,
        (select count(*)::int from orders.service_tasks t where t.merchant_id = sm.merchant_id
           and t.claimed_by = sm.id and t.status = 'claimed') as claimed_tasks,
        case when sm.user_id is not null then null
          when a.used_at is not null then 'active'
          when a.expires_at > now() then 'pending'
          else 'none' end as access
      from orders.staff_members sm
      left join orders.staff_access a on a.staff_member_id = sm.id
        and a.merchant_id = sm.merchant_id and a.revoked_at is null
      where sm.merchant_id = ${staff.merchantId} and sm.display_name is not null
        ${memberId ? sql`and sm.id = ${memberId}` : sql``}
      order by sm.is_active desc, sm.display_name, sm.id`,
  )
  return rows.map((member) => ({
    ...member,
    on_shift_since: isoDate(member.on_shift_since),
    me: member.id === staff.id,
  }))
}

export function changeStaff(db: Db, staff: Staff, { id, ...change }: StaffChange & { id: string }) {
  return asManager(db, staff, async (tx) => {
    const target = { id, merchantId: staff.merchantId }
    const current = await lockMember(tx, target)
    if (change.role === 'manager' && !current.hasAccount) throw new ApiError(409, 'account_required')
    await applyChange(tx, target, current, change)
    const [entry] = await findStaffEntries(tx, staff, id)
    return entry!
  })
}

/** Any role may leave, so it only locks the merchant. The role stays in case they come back. */
export function leaveMerchant(db: Db, staff: Staff): Promise<void> {
  return inTransaction(db, async (tx) => {
    await lockMerchant(tx, staff.merchantId)
    const current = await lockMember(tx, staff)
    await applyChange(tx, staff, current, { role: current.role, isActive: false })
  })
}

export async function lockMember(
  tx: Db,
  target: StaffRef,
): Promise<StaffChange & { hasAccount: boolean }> {
  const [member] = await queryRows<{ role: Role; is_active: boolean; has_account: boolean }>(
    tx,
    sql`
      select role, is_active, user_id is not null as has_account from orders.staff_members
      where id = ${target.id} and merchant_id = ${target.merchantId}
        and display_name is not null
      for no key update`,
  )
  if (!member) throw new ApiError(404, 'staff_not_found')
  return { role: member.role, isActive: member.is_active, hasAccount: member.has_account }
}

async function applyChange(tx: Db, target: StaffRef, current: StaffChange, next: StaffChange) {
  const isManager = ({ role, isActive }: StaffChange) => isActive && role === 'manager'
  if (isManager(current) && !isManager(next)) {
    // The lock on the merchant stops two managers from removing each other at once.
    const others = await queryRows(
      tx,
      sql`
        select 1 from orders.staff_members
        where merchant_id = ${target.merchantId} and id <> ${target.id}
          and is_active and role = 'manager' limit 1`,
    )
    if (others.length === 0) throw new ApiError(409, 'last_manager')
  }
  const canServe = next.isActive && next.role !== 'station'
  await tx.execute(sql`
    update orders.staff_members set role = ${next.role}, is_active = ${next.isActive},
      on_shift_since = case when ${canServe}::boolean then on_shift_since end
    where id = ${target.id} and merchant_id = ${target.merchantId}`)
  if (!canServe) await releaseClaimedTasks(tx, target)
  if (!next.isActive) {
    // The phone of somebody without an account. If they come back, they need another code.
    await tx.execute(sql`
      update orders.staff_access set revoked_at = now()
      where staff_member_id = ${target.id} and merchant_id = ${target.merchantId}
        and revoked_at is null`)
  }
}
