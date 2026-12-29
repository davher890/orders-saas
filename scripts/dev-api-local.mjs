#!/usr/bin/env node
// Starts the API with a local stand-in for Supabase Auth. Nothing here can reach the real
// project: of api/.dev.vars, which does not even have to exist, it only takes the keys of the
// alerts (scripts/push-keys.mjs), which belong to no project.
//
// Usage: npm run dev:local [-- --port 8787]     (in api/, with scripts/dev-db.sh start running)
//
// Accounts are kept in .dev-db/auth-users.json, so scripts/dev-db.sh reset deletes them too.
import { execFileSync, spawn } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { devNull } from 'node:os'
import { createRequire } from 'node:module'
import { join } from 'node:path'
import { parseArgs, parseEnv } from 'node:util'
import { assertDevDatabase, LocalAccounts, STAFF_PASSWORD } from './local-auth/accounts.mjs'
import { STAFF } from './local-auth/staff.mjs'

// Only this option: others, such as --var or --env-file, could point the API somewhere else.
let values
try {
  ;({ values } = parseArgs({ options: { port: { type: 'string', default: '8787' } } }))
} catch {
  console.error('dev:local: the only option is --port, as in: npm run dev:local -- --port 8790')
  process.exit(1)
}

const ROOT = join(import.meta.dirname, '..')
const API = join(ROOT, 'api')
const DEV_DB = join(ROOT, '.dev-db')
const pg = createRequire(join(API, 'package.json'))('pg')

/** Checks the database every time: another one could be on that port since the last. */
async function withDevDatabase(work) {
  const url = new URL(execFileSync(join(ROOT, 'scripts/dev-db.sh'), ['url'], { encoding: 'utf8' }))
  const client = new pg.Client({
    host: '127.0.0.1',
    port: Number(url.port),
    user: 'postgres',
    database: 'orders_dev',
    ssl: false,
    connectionTimeoutMillis: 3000,
  })
  client.on('error', () => {})
  try {
    await client.connect()
  } catch {
    throw new Error('The local database is not running. Start it with: scripts/dev-db.sh start')
  }
  try {
    await assertDevDatabase(client, join(DEV_DB, 'data'))
    await work(client)
  } finally {
    await client.end()
  }
  return url.port
}

/** Without them everything works, except the alerts and the unsubscribe links. */
function readOptionalKeys() {
  let saved = {}
  try {
    saved = parseEnv(readFileSync(join(API, '.dev.vars'), 'utf8'))
  } catch {
    // There is no file.
  }
  return {
    VAPID_PUBLIC_KEY: saved.VAPID_PUBLIC_KEY ?? '',
    VAPID_PRIVATE_KEY: saved.VAPID_PRIVATE_KEY ?? '',
    EMAIL_LINKS_KEY: saved.EMAIL_LINKS_KEY ?? '',
  }
}

const auth = new LocalAccounts(join(DEV_DB, 'auth-users.json'), async (ids) => {
  await withDevDatabase((client) =>
    client.query('insert into auth.users select unnest($1::uuid[]) on conflict do nothing', [ids]),
  )
})

let port
let bindings
try {
  port = await withDevDatabase(() => {})
  bindings = await auth.start()
} catch (err) {
  console.error(`dev:local: ${err.message}`)
  process.exit(1)
}

console.log(`Local accounts, no Supabase. Password of the test staff: ${STAFF_PASSWORD}`)
for (const email of Object.values(STAFF)) console.log(`  ${email}`)

// --var beats every other source of a value. The other two are for no other source to exist:
// with --env-file, Wrangler does not look for .dev.vars or .env, but it does read the environment.
const wrangler = spawn(
  process.execPath,
  [
    join(API, 'node_modules/wrangler/bin/wrangler.js'),
    'dev',
    '--port',
    values.port,
    '--env-file',
    devNull,
    ...Object.entries(bindings).flatMap(([name, value]) => ['--var', `${name}:${value}`]),
  ],
  {
    cwd: API,
    stdio: 'inherit',
    env: {
      ...process.env,
      ...bindings,
      // Not with --var: the arguments of a process can be seen by the others.
      ...readOptionalKeys(),
      // The same database as the accounts, also when it is on another port.
      CLOUDFLARE_HYPERDRIVE_LOCAL_CONNECTION_STRING_HYPERDRIVE: `postgresql://postgres:unused@127.0.0.1:${port}/orders_dev`,
    },
  },
)
// Ctrl+C reaches Wrangler by itself. This process waits for it to finish.
process.on('SIGINT', () => {})
process.on('SIGTERM', () => wrangler.kill())
wrangler.on('exit', (code) => process.exit(code ?? 1))
