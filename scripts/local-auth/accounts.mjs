// @ts-check
import { randomBytes, randomUUID, scryptSync, timingSafeEqual } from 'node:crypto'
import { existsSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { LocalAuthServer } from './server.mjs'
import { STAFF } from './staff.mjs'

/** For the six people of the seed. Only this stand-in accepts it. */
export const STAFF_PASSWORD = 'solo-en-local'
/** Refused as Supabase refuses leaked passwords, to be able to try that error. */
const WEAK_PASSWORDS = ['12345678', 'password', 'contraseña']

/** @typedef {{ id: string, salt: string, hash: string }} StoredUser */

/** The stand-in for development. Its accounts are kept in a file, with the password hashed. */
export class LocalAccounts extends LocalAuthServer {
  /**
   * @param {string} file
   * @param {(ids: string[]) => Promise<void>} saveIds adds users to auth.users, where the API
   *   expects them. Supabase does the same, because both share the database.
   */
  constructor(file, saveIds) {
    super()
    this.file = file
    this.saveIds = saveIds
    /** @type {Map<string, StoredUser>} */
    this.users = new Map(existsSync(file) ? Object.entries(JSON.parse(readFileSync(file, 'utf8'))) : [])
    this.staff = new Map(Object.entries(STAFF).map(([id, email]) => [email, id]))
  }

  async start() {
    await this.saveIds([...this.users.values()].map((user) => user.id))
    return super.start()
  }

  /**
   * @param {string} email
   * @param {string} password
   */
  async signIn(email, password) {
    const staffId = this.staff.get(email)
    if (staffId && password === STAFF_PASSWORD) return { id: staffId }
    const user = this.users.get(email)
    if (user && timingSafeEqual(hash(password, user.salt), Buffer.from(user.hash, 'base64url'))) {
      return { id: user.id }
    }
    return { refusedWith: 'invalid_credentials' }
  }

  /**
   * @param {string} email
   * @param {string} password
   */
  async createUser(email, password) {
    if (this.staff.has(email) || this.users.has(email)) return undefined
    const id = randomUUID()
    const salt = randomBytes(16).toString('base64url')
    const user = { id, salt, hash: hash(password, salt).toString('base64url') }
    // Taken from here on, even if the same request arrives twice at once.
    this.users.set(email, user)
    try {
      await this.saveIds([id])
    } catch (err) {
      this.users.delete(email)
      throw err
    }
    // In two steps, so that stopping halfway does not lose the accounts there were.
    writeFileSync(`${this.file}.new`, `${JSON.stringify(Object.fromEntries(this.users), null, 2)}\n`, {
      mode: 0o600,
    })
    renameSync(`${this.file}.new`, this.file)
    return id
  }

  /** @param {string} password */
  isWeak(password) {
    return WEAK_PASSWORDS.includes(password)
  }
}

/**
 * @param {string} password
 * @param {string} salt
 */
const hash = (password, salt) => scryptSync(password, salt, 32)

/**
 * Throws unless the connection is to the database of scripts/dev-db.sh in this repository.
 * @param {{ query: (sql: string) => Promise<{ rows: any[] }> }} client
 * @param {string} dataDirectory where that script keeps the cluster
 */
export async function assertDevDatabase(client, dataDirectory) {
  // The directory cannot be imitated by a tunnel or another server on the same port.
  const { rows } = await client.query(`
    select current_setting('data_directory') as directory,
      current_database() = 'orders_dev'
        and to_regclass('dev_db.applied_migrations') is not null
        and coalesce(obj_description(to_regclass('auth.users'), 'pg_class') = 'LOCAL DEV STUB', false)
        and not exists (select 1 from pg_roles where rolname like 'supabase%') as is_dev`)
  if (rows[0].directory !== dataDirectory || rows[0].is_dev !== true) {
    throw new Error('This is not the database of scripts/dev-db.sh: refusing to use it')
  }
}
