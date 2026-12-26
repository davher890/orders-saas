import { createHash, randomUUID } from 'node:crypto'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { answer, ISO, refusal, useStaffApi, UUID, type Role } from './staff-support'

const { as, call, expectConsistent, newMerchant, newPerson, onShift, query, race, ready, seat, tasks, tokenOf } =
  useStaffApi()

afterEach(expectConsistent)

type Bar = Awaited<ReturnType<typeof newMerchant>>
type Member = Bar['manager']
const invite = async (member: Member, role: Role = 'waiter') => {
  const res = await member.call('POST', '/manager/invitations', { role })
  expect(res.status).toBe(200)
  return res.body as { id: string; role: Role; token: string; expires_at: string }
}
const lookUp = (token: unknown) => call('POST', '/v1/invitations/lookup', undefined, { token })
const accept = (person: Awaited<ReturnType<typeof newPerson>>, token: unknown) =>
  person.call('POST', '/invitations/accept', { token })
const revoke = (member: Member, id: string) =>
  member.call('DELETE', `/manager/invitations/${id}`)
const pending = async (member: Member) =>
  (await member.call('GET', '/manager/invitations')).body.invitations as any[]
const change = (member: Member, id: string, role: Role, is_active = true) =>
  member.call('PUT', `/manager/staff/${id}`, { role, is_active })
const list = async (member: Member) => (await member.call('GET', '/manager/staff')).body.staff as any[]
const merchantRow = (bar: Bar) => ({ table: 'merchants', id: bar.id })

const INVALID = refusal(400, 'invalid_request')
const FORBIDDEN = refusal(403, 'forbidden')
const NOT_FOUND = refusal(404, 'invitation_not_found')
const NO_LONGER_VALID = refusal(410, 'invitation_invalid')
const LAST_MANAGER = refusal(409, 'last_manager')

describe('invitations', () => {
  it('let one person join with the role of the link', async () => {
    const bar = await newMerchant('Bar Uno')
    const link = await invite(bar.manager, 'station')
    expect(link).toEqual({
      id: UUID,
      role: 'station',
      token: expect.stringMatching(/^[\w-]{43}$/),
      expires_at: ISO,
    })
    const days = (Date.parse(link.expires_at) - Date.now()) / 86_400_000
    expect(days).toBeGreaterThan(6.99)
    expect(days).toBeLessThan(7.01)
    expect(await pending(bar.manager)).toEqual([
      {
        id: link.id,
        role: 'station',
        created_at: ISO,
        expires_at: link.expires_at,
        created_by_name: 'Encargada',
      },
    ])

    const seen = await lookUp(link.token)
    expect(answer(seen)).toEqual([
      200,
      { merchant_name: 'Bar Uno', role: 'station', expires_at: link.expires_at },
    ])
    expect(seen.headers.get('Cache-Control')).toBe('no-store')

    const person = await newPerson('Luis')
    // The second one is a retry.
    for (let i = 0; i < 2; i++) {
      expect(answer(await accept(person, link.token))).toEqual([
        200,
        { id: bar.id, name: 'Bar Uno', role: 'station' },
      ])
    }
    expect((await person.call('GET', '/account')).body.merchants).toHaveLength(1)
    expect(await pending(bar.manager)).toEqual([])
    expect(answer(await accept(await newPerson(), link.token))).toEqual(NO_LONGER_VALID)
    expect(answer(await lookUp(link.token))).toEqual(NOT_FOUND)
    expect(answer(await revoke(bar.manager, link.id))).toEqual(refusal(409, 'invitation_used'))
  })

  it('are stored without their token, which is never logged', async () => {
    const log = vi.spyOn(console, 'error').mockImplementation(() => {})
    const bar = await newMerchant()
    const { id, token } = await invite(bar.manager)
    const [stored] = await query('select * from orders.staff_invitations where id = $1', [id])
    expect(stored!.token_hash).toBe(createHash('sha256').update(token).digest('hex'))
    expect(JSON.stringify(stored)).not.toContain(token)
    await query('alter table orders.staff_invitations rename to hidden')
    try {
      expect((await lookUp(token)).status).toBe(500)
    } finally {
      await query('alter table orders.hidden rename to staff_invitations')
    }
    const logged = JSON.stringify(log.mock.calls)
    log.mockRestore()
    expect(logged).toContain('42P01')
    expect(logged).not.toContain(token)
    expect(logged).not.toContain(stored!.token_hash)
  })

  it.each([
    ['expired', `update orders.staff_invitations set created_at = now() - interval '8 days', expires_at = now() where id = $1`],
    ['revoked', 'update orders.staff_invitations set revoked_at = now() where id = $1'],
    ['of a manager who no longer is', `update orders.staff_members set role = 'waiter' where id = (select created_by from orders.staff_invitations where id = $1)`],
    ['of a manager who has left', `update orders.staff_members set is_active = false where id = (select created_by from orders.staff_invitations where id = $1)`],
  ])('stop working when they are %s, and looking them up does not say why', async (_name, sql) => {
    const bar = await newMerchant()
    const other = await bar.hire('manager')
    const { id, token } = await invite(other)
    await query(sql, [id])
    expect(answer(await lookUp(token))).toEqual(NOT_FOUND)
    expect(answer(await accept(await newPerson(), token))).toEqual(NO_LONGER_VALID)
    expect(await pending(bar.manager)).toEqual([])
    expect(await list(bar.manager)).toHaveLength(2)
  })

  it('answer the same to any token that does not exist', async () => {
    const person = await newPerson()
    const { token } = await invite((await newMerchant()).manager)
    for (const wrong of ['', 'x', token.slice(0, -1), `${token} `, 'A'.repeat(43)]) {
      expect(answer(await lookUp(wrong))).toEqual(NOT_FOUND)
      expect(answer(await accept(person, wrong))).toEqual(NOT_FOUND)
    }
    for (const wrong of [undefined, null, 1, 'a'.repeat(1001)]) {
      expect(answer(await lookUp(wrong))).toEqual(INVALID)
      expect(answer(await accept(person, wrong))).toEqual(INVALID)
    }
  })

  it('need the name of the person, and are not spent on somebody who is already here', async () => {
    const bar = await newMerchant()
    const { token } = await invite(bar.manager, 'manager')
    expect(answer(await accept(await newPerson(null), token))).toEqual(refusal(409, 'name_required'))

    const waiter = await bar.hire('waiter')
    const again = await call('POST', '/v1/invitations/accept', waiter.token, { token })
    expect(answer(again)).toEqual(refusal(409, 'already_member'))
    expect((await waiter.call('GET', '/staff/me')).body.role).toBe('waiter')
    expect((await accept(await newPerson(), token)).status).toBe(200)
  })

  it('bring back somebody who had left, as the same person', async () => {
    const bar = await newMerchant()
    const waiter = await bar.hire('waiter')
    expect((await waiter.call('POST', '/staff/leave')).status).toBe(204)
    const { token } = await invite(bar.manager, 'station')
    const back = await call('POST', '/v1/invitations/accept', waiter.token, { token })
    expect(answer(back)).toEqual([200, { id: bar.id, name: 'Bar de prueba', role: 'station' }])
    expect((await waiter.call('GET', '/staff/me')).body).toMatchObject({
      id: waiter.staffId,
      role: 'station',
      on_shift_since: null,
    })
    // A link already used does not bring them back a second time.
    await waiter.call('POST', '/staff/leave')
    expect(answer(await call('POST', '/v1/invitations/accept', waiter.token, { token }))).toEqual(
      NO_LONGER_VALID,
    )
  })

  it('can be revoked, more than once', async () => {
    const bar = await newMerchant()
    const { id, token } = await invite(bar.manager)
    for (let i = 0; i < 2; i++) expect(answer(await revoke(bar.manager, id))).toEqual([204, undefined])
    expect(answer(await lookUp(token))).toEqual(NOT_FOUND)
    expect(answer(await revoke(bar.manager, randomUUID()))).toEqual(NOT_FOUND)
    expect(answer(await revoke(bar.manager, 'x'))).toEqual(INVALID)
  })

  it('can be 50 at a time, counting only those that work', async () => {
    const bar = await newMerchant()
    const other = await bar.hire('manager')
    await query(
      `insert into orders.staff_invitations (merchant_id, role, token_hash, created_by, expires_at)
       select $1, 'waiter', gen_random_uuid(), $2, now() + interval '1 day' from generate_series(1, 49)`,
      [bar.id, other.staffId],
    )
    const last = await invite(bar.manager)
    const send = () => bar.manager.call('POST', '/manager/invitations', { role: 'waiter' })
    expect(answer(await send())).toEqual(refusal(409, 'too_many_invitations'))
    await revoke(bar.manager, last.id)
    expect((await send()).status).toBe(200)
    // Those of somebody who no longer manages do not appear in the list, so they do not count.
    await change(bar.manager, other.staffId, 'waiter')
    expect((await send()).status).toBe(200)
  })

  it('reject malformed data', async () => {
    const bar = await newMerchant()
    for (const body of [undefined, {}, { role: 'owner' }, { role: 'waiter', days: 30 }]) {
      expect(answer(await bar.manager.call('POST', '/manager/invitations', body))).toEqual(INVALID)
    }
  })

  it('let in only the first of two people', async () => {
    const bar = await newMerchant()
    const { token } = await invite(bar.manager)
    const [one, two] = [await newPerson(), await newPerson()]
    const [first, second] = await race(merchantRow(bar), () => accept(one, token), () => accept(two, token))
    expect([first.status, answer(second)]).toEqual([200, NO_LONGER_VALID])
    expect(await list(bar.manager)).toHaveLength(2)
  })

  it('let the same person in once with two links', async () => {
    const bar = await newMerchant()
    const [one, two] = [await invite(bar.manager), await invite(bar.manager, 'manager')]
    const person = await newPerson()
    const [first, second] = await race(
      merchantRow(bar),
      () => accept(person, one.token),
      () => accept(person, two.token),
    )
    expect([first.status, answer(second)]).toEqual([200, refusal(409, 'already_member')])
    expect((await pending(bar.manager)).map((each) => each.id)).toEqual([two.id])
  })

  it.each([true, false])('are either used or revoked (used first: %s)', async (usedFirst) => {
    const bar = await newMerchant()
    const { id, token } = await invite(bar.manager)
    const person = await newPerson()
    const join = () => accept(person, token)
    const cancel = () => revoke(bar.manager, id)
    if (usedFirst) {
      const [joined, refused] = await race(merchantRow(bar), join, cancel)
      expect([joined.status, answer(refused)]).toEqual([200, refusal(409, 'invitation_used')])
    } else {
      const [cancelled, refused] = await race(merchantRow(bar), cancel, join)
      expect([cancelled.status, answer(refused)]).toEqual([204, NO_LONGER_VALID])
    }
  })

  it('stop working if whoever created them is demoted at that moment', async () => {
    const bar = await newMerchant()
    const other = await bar.hire('manager')
    const { token } = await invite(other)
    const person = await newPerson()
    const [demoted, refused] = await race(
      merchantRow(bar),
      () => change(bar.manager, other.staffId, 'waiter'),
      () => accept(person, token),
    )
    expect([demoted.status, answer(refused)]).toEqual([200, NO_LONGER_VALID])
  })

  it('keep the name equal everywhere if it changes while joining', async () => {
    const bar = await newMerchant()
    const { token } = await invite(bar.manager)
    const person = await newPerson('Antes')
    const [joined, renamed] = await race(
      merchantRow(bar),
      () => accept(person, token),
      () => person.call('PUT', '/account', { name: 'Después' }),
    )
    expect([joined.status, renamed.status]).toEqual([200, 200])
    expect((await list(bar.manager)).map((each) => each.name)).toEqual(['Después', 'Encargada'])
  })
})

describe('staff', () => {
  it('are listed with those active first', async () => {
    const bar = await newMerchant()
    const ana = await bar.hire('waiter', { name: 'Ana', onShift: true })
    const zoe = await bar.hire('station', { name: 'Zoe' })
    await change(bar.manager, ana.staffId, 'waiter', false)
    const entry = (member: Member, name: string, role: Role, more = {}) => ({
      id: member.staffId,
      name,
      role,
      is_active: true,
      on_shift_since: null,
      claimed_tasks: 0,
      me: false,
      access: null,
      ...more,
    })
    expect(await list(bar.manager)).toEqual([
      entry(bar.manager, 'Encargada', 'manager', { me: true }),
      entry(zoe, 'Zoe', 'station'),
      entry(ana, 'Ana', 'waiter', { is_active: false }),
    ])
  })

  it('can be deactivated and reactivated, at once and more than once', async () => {
    const bar = await newMerchant()
    const waiter = await bar.hire('waiter', { onShift: true })
    for (const is_active of [false, false, true, true]) {
      expect(answer(await change(bar.manager, waiter.staffId, 'waiter', is_active))).toEqual([
        200,
        {
          id: waiter.staffId,
          name: 'Personal',
          role: 'waiter',
          is_active,
          on_shift_since: null,
          claimed_tasks: 0,
          me: false,
          access: null,
        },
      ])
      expect((await waiter.call('GET', '/staff/me')).status).toBe(is_active ? 200 : 403)
    }
  })

  it('keep their shift between waiter and manager, and lose it as a station', async () => {
    const bar = await newMerchant()
    const waiter = await bar.hire('waiter', { onShift: true })
    expect((await change(bar.manager, waiter.staffId, 'manager')).body.on_shift_since).toEqual(ISO)
    expect((await waiter.call('GET', '/manager/tables')).status).toBe(200)
    expect((await change(bar.manager, waiter.staffId, 'waiter')).body.on_shift_since).toEqual(ISO)
    expect((await change(bar.manager, waiter.staffId, 'station')).body.on_shift_since).toBeNull()
  })

  it('reject malformed data and somebody unknown', async () => {
    const bar = await newMerchant()
    const url = `/manager/staff/${bar.manager.staffId}`
    for (const body of [undefined, {}, { role: 'manager' }, { is_active: true }, { role: 'x', is_active: true }, { role: 'manager', is_active: true, name: 'X' }]) {
      expect(answer(await bar.manager.call('PUT', url, body))).toEqual(INVALID)
    }
    expect(answer(await change(bar.manager, randomUUID(), 'waiter'))).toEqual(
      refusal(404, 'staff_not_found'),
    )
  })
})

describe('the last manager', () => {
  it('cannot leave, be demoted or be deactivated', async () => {
    const bar = await newMerchant()
    const { manager } = bar
    const former = await bar.hire('manager')
    await change(manager, former.staffId, 'manager', false)
    expect(answer(await change(manager, manager.staffId, 'waiter'))).toEqual(LAST_MANAGER)
    expect(answer(await change(manager, manager.staffId, 'manager', false))).toEqual(LAST_MANAGER)
    expect(answer(await manager.call('POST', '/staff/leave'))).toEqual(LAST_MANAGER)
    expect((await change(manager, manager.staffId, 'manager')).status).toBe(200)

    await change(manager, former.staffId, 'manager')
    expect(answer(await manager.call('POST', '/staff/leave'))).toEqual([204, undefined])
    expect(answer(await manager.call('POST', '/staff/leave'))).toEqual(refusal(403, 'not_staff'))
  })

  it('is still there after two managers demote each other at once', async () => {
    const bar = await newMerchant()
    const other = await bar.hire('manager')
    const [first, second] = await race(
      merchantRow(bar),
      () => change(bar.manager, other.staffId, 'waiter'),
      () => change(other, bar.manager.staffId, 'waiter'),
    )
    expect([first.status, answer(second)]).toEqual([200, FORBIDDEN])
  })

  it('is still there after two managers leave at once', async () => {
    const bar = await newMerchant()
    const other = await bar.hire('manager')
    const [first, second] = await race(
      merchantRow(bar),
      () => bar.manager.call('POST', '/staff/leave'),
      () => other.call('POST', '/staff/leave'),
    )
    expect([first.status, answer(second)]).toEqual([204, LAST_MANAGER])
  })

  it('lets somebody demoted meanwhile change nothing else', async () => {
    const bar = await newMerchant()
    const other = await bar.hire('manager')
    const [, refused] = await race(
      merchantRow(bar),
      () => change(bar.manager, other.staffId, 'waiter'),
      () => other.call('POST', '/manager/tables', { labels: ['Barra'] }),
    )
    expect(answer(refused)).toEqual(FORBIDDEN)
    expect((await bar.manager.call('GET', '/manager/tables')).body.tables).toEqual([])
  })
})

describe('somebody who stops working with alerts accepted', () => {
  const waiterId = '70000000-0000-4000-8000-000000000001'
  const update = (role: Role, is_active: boolean) =>
    call(
      'PUT',
      `/v1/manager/staff/${waiterId}`,
      tokenOf('manager'),
      { role, is_active },
      '10000000-0000-4000-8000-000000000001',
    )
  const claim = (id: string) => as('waiter', 'POST', `/tasks/${id}/claim`)
  /** Two deliveries of one table and station, both claimed by the waiter. */
  const claimTwo = async () => {
    const { itemIds } = await seat([4, 4])
    for (const item of itemIds) {
      await ready(item)
      await claim((await tasks()).find((task) => task.status === 'open').id)
    }
    expect((await tasks()).map((task) => task.status)).toEqual(['claimed', 'claimed'])
  }

  it.each<[string, () => Promise<{ status: number }>]>([
    ['is deactivated', () => update('waiter', false)],
    ['becomes a station', () => update('station', true)],
    ['leaves', () => as('waiter', 'POST', '/leave')],
  ])('frees them when they %s, merging the deliveries', async (_name, stop) => {
    await claimTwo()
    expect((await stop()).status).toBeLessThan(300)
    const seen = (await as('manager', 'GET', '/tasks')).body.tasks
    expect(seen.map((task: any) => [task.status, task.claimed_by, task.items.length])).toEqual([
      ['open', null, 2],
    ])
  })

  it('keeps them when they become a manager', async () => {
    await claimTwo()
    expect((await update('manager', true)).body).toMatchObject({ claimed_tasks: 2, on_shift_since: ISO })
  })

  it.each([true, false])('never keeps one claimed at that moment (claimed first: %s)', async (claimedFirst) => {
    await seat([4], { confirmed: false })
    const [task] = await tasks()
    const lock = { table: 'staff_members', id: waiterId }
    const stop = () => update('waiter', false)
    if (claimedFirst) {
      const [claimed, stopped] = await race(lock, () => claim(task.id), stop)
      expect([claimed.status, stopped.body.claimed_tasks]).toEqual([200, 0])
    } else {
      const [stopped, refused] = await race(lock, stop, () => claim(task.id))
      expect([stopped.status, answer(refused)]).toEqual([200, refusal(409, 'not_on_shift')])
    }
    expect((await as('manager', 'GET', '/tasks')).body.tasks[0].status).toBe('open')
  })

  it('is released once if they end the shift at the same time', async () => {
    await claimTwo()
    const [stopped, ended] = await race(
      { table: 'staff_members', id: waiterId },
      () => update('waiter', false),
      () => as('waiter', 'PUT', '/shift', { on_shift: false }),
    )
    expect([stopped.status, ended.body.released_tasks]).toEqual([200, 0])
  })

  it('stops customers from ordering if nobody else is on shift', async () => {
    await update('waiter', false)
    expect((await call('GET', '/v1/t/a0000000-0000-4000-8000-000000000001/menu')).body.accepting_orders).toBe(false)
    await onShift('manager')
    expect((await call('GET', '/v1/t/a0000000-0000-4000-8000-000000000001/menu')).body.accepting_orders).toBe(true)
  })
})
