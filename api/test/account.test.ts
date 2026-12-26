import { randomUUID } from 'node:crypto'
import { afterEach, describe, expect, it } from 'vitest'
import { answer, ISO, refusal, staffId, useStaffApi } from './staff-support'
import { merchantId } from './support'

const { as, call, expectConsistent, newMerchant, newPerson, query, race, seat, tasks, tokenOf } =
  useStaffApi()

afterEach(expectConsistent)

const INVALID = refusal(400, 'invalid_request')

describe('account', () => {
  it('has no name until the person gives one, and then can change it', async () => {
    const person = await newPerson(null)
    expect(answer(await person.call('GET', '/account'))).toEqual([200, { name: null, merchants: [] }])
    for (const name of ['Ana', 'Ana', 'Ana María']) {
      const saved = await person.call('PUT', '/account', { name: ` ${name} ` })
      expect(answer(saved)).toEqual([200, { name, merchants: [] }])
    }
    expect((await person.call('GET', '/account')).body.name).toBe('Ana María')
  })

  it('shows a new name at every merchant', async () => {
    const bar = await newMerchant()
    await bar.manager.call('PUT', '/account', { name: 'Marta' })
    expect((await bar.manager.call('GET', '/staff/me')).body.name).toBe('Marta')
    expect((await bar.manager.call('GET', '/manager/staff')).body.staff).toMatchObject([
      { name: 'Marta', me: true },
    ])
  })

  it.each([undefined, {}, { name: '' }, { name: ' ' }, { name: null }, { name: 'a'.repeat(61) }, { name: 'A', merchants: [] }])(
    'rejects a malformed name: %#',
    async (body) => {
      const person = await newPerson(null)
      expect(answer(await person.call('PUT', '/account', body))).toEqual(INVALID)
      expect((await person.call('PUT', '/account', { name: '🍺'.repeat(60) })).status).toBe(200)
    },
  )

  it('asks to sign in again if the user has been deleted from Supabase', async () => {
    const person = await newPerson(null)
    await person.call('GET', '/account')
    await query('delete from auth.users where id = $1', [person.id])
    expect(answer(await person.call('PUT', '/account', { name: 'Ana' }))).toEqual(
      refusal(401, 'session_expired'),
    )
  })
})

describe('creating a merchant', () => {
  const create = (person: Awaited<ReturnType<typeof newPerson>>, id: string, name: unknown = 'Bar') =>
    person.call('POST', '/account/merchants', { id, name })

  it('makes whoever creates it its manager, and a retry changes nothing', async () => {
    const person = await newPerson('Ana')
    const id = randomUUID()
    const created = [200, { id, name: 'Bar Ñu', role: 'manager' }]
    expect(answer(await create(person, id, ' Bar Ñu '))).toEqual(created)
    expect(answer(await create(person, id.toUpperCase(), 'Otro nombre'))).toEqual(created)
    expect((await person.call('GET', '/account')).body).toEqual({ name: 'Ana', merchants: [created[1]] })
    expect((await person.call('GET', '/manager/staff', undefined, id)).body.staff).toEqual([
      {
        id: expect.any(String),
        name: 'Ana',
        role: 'manager',
        is_active: true,
        on_shift_since: null,
        claimed_tasks: 0,
        me: true,
        access: null,
      },
    ])
  })

  it('creates one when the request is sent twice at once', async () => {
    const person = await newPerson()
    const id = randomUUID()
    const send = () => create(person, id)
    const results = await race({ table: 'accounts', key: 'user_id', id: person.id }, send, send)
    expect(results.map((res) => res.status)).toEqual([200, 200])
    expect(await query('select 1 from orders.staff_members where merchant_id = $1', [id])).toHaveLength(1)
  })

  it('ends with one name everywhere if it changes meanwhile', async () => {
    const person = await newPerson('Antes')
    const id = randomUUID()
    const [created, renamed] = await race(
      { table: 'accounts', key: 'user_id', id: person.id },
      () => create(person, id),
      () => person.call('PUT', '/account', { name: 'Después' }),
    )
    expect([created.status, renamed.status]).toEqual([200, 200])
    expect((await person.call('GET', '/staff/me', undefined, id)).body.name).toBe('Después')
  })

  it('has no limit', async () => {
    const person = await newPerson()
    for (let i = 0; i < 8; i++) expect((await create(person, randomUUID())).status).toBe(200)
    expect((await person.call('GET', '/account')).body.merchants).toHaveLength(8)
  })

  it('needs a name, and an id that nobody else has used', async () => {
    expect(answer(await create(await newPerson(null), randomUUID()))).toEqual(
      refusal(409, 'name_required'),
    )
    const taken = refusal(409, 'request_conflict')
    expect(answer(await create(await newPerson(), merchantId(1)))).toEqual(taken)
    const bar = await newMerchant()
    expect(answer(await create(await newPerson(), bar.id))).toEqual(taken)
  })

  it('rejects malformed data', async () => {
    const person = await newPerson()
    for (const [id, name] of [['x', 'Bar'], [randomUUID(), ''], [randomUUID(), 'a'.repeat(81)], [randomUUID(), 1]]) {
      expect(answer(await create(person, id as string, name))).toEqual(INVALID)
    }
    const extra = { id: randomUUID(), name: 'Bar', role: 'waiter' }
    expect(answer(await person.call('POST', '/account/merchants', extra))).toEqual(INVALID)
  })

  it('can be renamed by its managers', async () => {
    const bar = await newMerchant('Bar Uno')
    expect(answer(await bar.manager.call('PUT', '/manager/merchant', { name: ' Bar Dos ' }))).toEqual([
      200,
      { id: bar.id, name: 'Bar Dos' },
    ])
    expect((await bar.manager.call('GET', '/staff/me')).body.merchant_name).toBe('Bar Dos')
    for (const body of [{ name: '' }, { name: 'a'.repeat(81) }, { id: bar.id, name: 'X' }]) {
      expect(answer(await bar.manager.call('PUT', '/manager/merchant', body))).toEqual(INVALID)
    }
  })
})

describe('a deleted account', () => {
  it('leaves its tasks, staff and history readable, without a name', async () => {
    const person = await newPerson('Temporal')
    const [member] = await query(
      `insert into orders.staff_members (merchant_id, user_id, display_name, role, on_shift_since)
       values ($1, $2, 'Temporal', 'waiter', now()) returning id`,
      [merchantId(1), person.id],
    )
    const bar = await seat([4], { confirmed: false })
    const rejected = await seat([4], { table: 2, confirmed: false })
    const [task, other] = await tasks()
    await query(
      `update orders.service_tasks set status = 'claimed', claimed_by = $1, claimed_at = now()
       where id = any($2)`,
      [member!.id, [task.id, other.id]],
    )
    await as('waiter', 'POST', `/sessions/${rejected.sessionId}/reject`)
    await query('update orders.table_sessions set closed_by = $1 where id = $2', [
      member!.id,
      rejected.sessionId,
    ])
    await query('delete from auth.users where id = $1', [person.id])

    const nameless = { id: member!.id, name: null }
    expect((await tasks())[0].claimed_by).toEqual({ ...nameless, me: false })
    expect(answer(await as('waiter', 'POST', `/tasks/${task.id}/claim`))).toEqual([
      409,
      { error: 'already_claimed', claimed_by: nameless },
    ])
    const manage = (path: string) =>
      call('GET', `/v1/manager${path}`, tokenOf('manager'), undefined, merchantId(1))
    const { staff } = (await manage('/staff')).body
    expect(staff.map((entry: any) => entry.id)).not.toContain(member!.id)
    expect((await manage('/orders/history')).body.sessions).toMatchObject([
      { id: rejected.sessionId, closed_by_name: null, closed_at: ISO, rejected: true },
    ])
    // Nobody is stuck: a manager can release it and another waiter can take it.
    expect((await as('manager', 'POST', `/tasks/${task.id}/release`)).status).toBe(200)
    expect((await as('waiter', 'POST', `/tasks/${task.id}/claim`)).body.claimed_by.id).toBe(
      staffId('waiter'),
    )
    await as('waiter', 'POST', `/sessions/${bar.sessionId}/confirm`)
  })
})
