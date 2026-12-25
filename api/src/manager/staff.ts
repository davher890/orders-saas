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

/** Without those whose account has been deleted: nothing can be done with them. */
async function findStaffEntries(db: Db, staff: Staff, memberId?: string) {
  const rows = await queryRows<{
    id: string
    name: string
    role: Role
    is_active: boolean
    on_shift_since: string | null
    claimed_tasks: number
  }>(
    db,
    sql`
      select sm.id, sm.display_name as name, sm.role, sm.is_active, sm.on_shift_since,
        (select count(*)::int from orders.service_tasks t where t.merchant_id = sm.merchant_id
           and t.claimed_by = sm.id and t.status = 'claimed') as claimed_tasks
      from orders.staff_members sm
      where sm.merchant_id = ${staff.merchantId} and sm.user_id is not null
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
    await applyChange(tx, target, await lockMember(tx, target), change)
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

async function lockMember(tx: Db, target: StaffRef): Promise<StaffChange> {
  const [member] = await queryRows<{ role: Role; is_active: boolean }>(
    tx,
    sql`
      select role, is_active from orders.staff_members
      where id = ${target.id} and merchant_id = ${target.merchantId} and user_id is not null
      for no key update`,
  )
  if (!member) throw new ApiError(404, 'staff_not_found')
  return { role: member.role, isActive: member.is_active }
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
}
