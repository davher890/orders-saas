import { mkdtempSync, readFileSync, rmSync, statSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import {
  assertDevDatabase,
  LocalAccounts,
  STAFF_PASSWORD,
} from '../../scripts/local-auth/accounts.mjs'
import { answer, refusal, useStaffApi, userId } from './staff-support'

// The API with the stand-in of `npm run dev:local`, instead of the one of the other tests.
const { call, connect, env, query } = useStaffApi()

const person = { name: 'Ana', email: 'Ana@Example.com', password: 'a long password' }
const signUp = (change: object = {}) =>
  call('POST', '/v1/auth/sign-up', undefined, { ...person, ...change })
const login = (email: string, password: string) =>
  call('POST', '/v1/auth/login', undefined, { email, password })

let folder: string
let file: string
let auth: LocalAccounts
const start = async () => {
  auth = new LocalAccounts(file, async (ids) => {
    await query('insert into auth.users select unnest($1::uuid[]) on conflict do nothing', [ids])
  })
  Object.assign(env, await auth.start())
}
beforeEach(async () => {
  folder = mkdtempSync(join(tmpdir(), 'orders-auth-'))
  file = join(folder, 'users.json')
  await start()
})
afterEach(async () => {
  await auth.stop()
  rmSync(folder, { recursive: true })
})

describe('the local accounts', () => {
  it('know the test staff, with one password', async () => {
    const res = await login('orders-camarera@example.com', STAFF_PASSWORD)
    expect(res.body.account).toMatchObject({ name: 'Camarera de prueba', merchants: [{ role: 'waiter' }] })
    expect((await query('select user_id from orders.accounts where display_name = $1', [res.body.account.name]))[0]).toEqual(
      { user_id: userId('waiter') },
    )
    expect((await login('orders-camarera@example.com', 'x')).status).toBe(401)
    expect(answer(await signUp({ email: 'orders-camarera@example.com' }))).toEqual(
      refusal(409, 'email_taken'),
    )
  })

  it('survive a restart, but sessions do not', async () => {
    const first = await signUp()
    expect([first.status, first.body.account]).toEqual([200, { name: 'Ana', merchants: [] }])
    await auth.stop()
    await start()
    const { refresh_token } = first.body
    expect((await call('POST', '/v1/auth/refresh', undefined, { refresh_token })).status).toBe(401)
    expect((await login('ana@example.com', person.password)).body.account.name).toBe('Ana')
    expect(answer(await signUp())).toEqual(refusal(409, 'email_taken'))
  })

  it('keep the password hashed, in a file only for its owner', async () => {
    await signUp()
    expect(readFileSync(file, 'utf8')).toContain('ana@example.com')
    expect(readFileSync(file, 'utf8')).not.toContain(person.password)
    expect(statSync(file).mode & 0o777).toBe(0o600)
  })

  it('refuse a password known to be weak', async () => {
    expect(answer(await signUp({ password: '12345678' }))).toEqual(refusal(400, 'weak_password'))
  })

  it('are not created if the database cannot save them', async () => {
    const log = vi.spyOn(console, 'error').mockImplementation(() => {})
    const { saveIds } = auth
    auth.saveIds = async () => {
      throw new Error('no database')
    }
    expect((await signUp()).status).toBe(503)
    expect(JSON.stringify(log.mock.calls)).not.toContain(person.password)
    log.mockRestore()
    auth.saveIds = saveIds
    expect((await signUp()).status).toBe(200)
  })

  it('listen only on this computer', () => {
    expect(auth.server.address()).toMatchObject({ address: '127.0.0.1' })
  })

  it('refuse a database that is not the one for development', async () => {
    const client = await connect()
    try {
      const [{ directory }] = (await client.query(`select current_setting('data_directory') as directory`)).rows
      // Right cluster and wrong database, and the other way round.
      await expect(assertDevDatabase(client, directory)).rejects.toThrow('refusing')
      const is_dev = { query: async () => ({ rows: [{ directory: '/other', is_dev: true }] }) }
      await expect(assertDevDatabase(is_dev, directory)).rejects.toThrow('refusing')
    } finally {
      await client.end()
    }
  })
})
