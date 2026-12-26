#!/usr/bin/env node
// Installs the schema `orders` in the Supabase project of api/.dev.vars, which another
// application shares. It only creates things of its own: the schema `orders`, the schema
// `orders_migrations`, with what has been applied, and the role `orders_api`, with which the API
// connects and which cannot read or write anything outside `orders`.
//
// Usage: node scripts/supabase-db.mjs check    read only: says what there is and what is missing
//        node scripts/supabase-db.mjs apply    applies the missing migrations, all or nothing
//
// Both need SUPABASE_DB_URL in api/.dev.vars, and `apply` adds ORDERS_DATABASE_URL there.
//
// Without the password of the database, the first installation can be done by hand:
//        node scripts/supabase-db.mjs sql             writes a file for the SQL Editor of Supabase
//        node scripts/supabase-db.mjs connect <host>  saves ORDERS_DATABASE_URL with its password
// And so can each new migration, which needs no password:
//        node scripts/supabase-db.mjs sql <migration>
// <host> is that of the "Session pooler", in "Connect".
import { createHash, randomBytes } from 'node:crypto'
import { appendFileSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { join } from 'node:path'
import { parseEnv } from 'node:util'

const ROOT = join(import.meta.dirname, '..')
const VARS = join(ROOT, 'api/.dev.vars')
const MIGRATIONS = join(ROOT, 'supabase/migrations')
// Git-ignored: it holds the password of the role.
const INSTALL_SQL = join(ROOT, '.dev-db/supabase-install.sql')
const UPDATE_SQL = join(ROOT, '.dev-db/supabase-update.sql')
const pg = createRequire(join(ROOT, 'api/package.json'))('pg')

const migrations = readdirSync(MIGRATIONS)
  .filter((name) => name.endsWith('.sql'))
  .sort()
  .map((name) => {
    const text = readFileSync(join(MIGRATIONS, name), 'utf8')
    return { name, text, sha256: createHash('sha256').update(text).digest('hex') }
  })

const CREATE_HISTORY = `
  create schema if not exists orders_migrations;
  create table if not exists orders_migrations.applied (
    name text primary key, sha256 text not null, applied_at timestamptz not null default now());
  revoke all on schema orders_migrations from public;
  alter table orders_migrations.applied enable row level security;`
const GRANTS = `
  revoke all on schema orders from public;
  grant usage on schema orders to orders_api;
  grant select, insert, update, delete on all tables in schema orders to orders_api;`
// Tables have RLS without policies, which keeps everybody else out. This role skips it.
const createRole = (password) => `create role orders_api login bypassrls password '${password}';`

/** The whole first installation, to run by hand. It fails, without changes, if it was done. */
export function installSql(password) {
  return [
    '-- First installation of the schema `orders`. All or nothing.',
    'begin;',
    `set local lock_timeout = '3s';`,
    // Not "if not exists": an existing schema must stop everything.
    'create schema orders_migrations;',
    CREATE_HISTORY,
    ...migrations.flatMap(({ name, text, sha256 }) => [
      `-- ${name}`,
      text,
      `insert into orders_migrations.applied (name, sha256) values ('${name}', '${sha256}');`,
    ]),
    createRole(password),
    GRANTS,
    'commit;',
    '',
  ].join('\n')
}

/** One migration, to run by hand. It fails, without changes, unless it is the next one. */
export function updateSql(name) {
  const index = migrations.findIndex((migration) => migration.name === name)
  if (index < 1) throw new Error(`There is no later migration called ${name}`)
  const previous = migrations
    .slice(0, index)
    .map((each) => `('${each.name}', '${each.sha256}')`)
    .join(', ')
  const { text, sha256 } = migrations[index]
  return [
    `-- ${name}. All or nothing.`,
    'begin;',
    `set local lock_timeout = '3s';`,
    'do $check$ begin',
    `  if exists (select 1 from orders_migrations.applied where name = '${name}') then`,
    `    raise exception 'This migration has already been applied';`,
    '  end if;',
    `  if (select count(*) from orders_migrations.applied) <> ${index} or exists (`,
    `    (values ${previous}) except select name, sha256 from orders_migrations.applied) then`,
    `    raise exception 'The migrations applied before are not the expected ones';`,
    '  end if;',
    'end $check$;',
    text,
    `insert into orders_migrations.applied (name, sha256) values ('${name}', '${sha256}');`,
    GRANTS,
    'commit;',
    '',
  ].join('\n')
}

/** What is there. It changes nothing. */
export async function inspect(client) {
  const { rows } = await client.query(`
    select current_setting('server_version') as version,
      to_regclass('auth.users') is not null as has_users,
      to_regnamespace('orders') is not null as has_schema,
      to_regclass('orders_migrations.applied') is not null as has_history,
      exists (select 1 from pg_roles where rolname = 'orders_api') as has_role,
      (select rolbypassrls from pg_roles where rolname = current_user) as can_bypass_rls`)
  const state = rows[0]
  const applied = state.has_history
    ? (await client.query('select name, sha256 from orders_migrations.applied')).rows
    : []
  for (const { name, sha256 } of applied) {
    if (migrations.find((m) => m.name === name)?.sha256 !== sha256) {
      throw new Error(`${name} is not the one that was applied. Applied migrations are never edited.`)
    }
  }
  if (!state.has_users) throw new Error('There is no auth.users: this is not a Supabase project.')
  if (state.has_schema && !state.has_history) {
    throw new Error('There is already a schema "orders" that this script did not create.')
  }
  const missing = migrations.filter((m) => !applied.some(({ name }) => name === m.name))
  return { ...state, missing }
}

/** Applies what is missing in one transaction. Returns the password of the role if it is new. */
export async function install(client) {
  await client.query('begin')
  try {
    // The keys to auth.users lock it for an instant: better to fail than to make sign-ins wait.
    await client.query(`set local lock_timeout = '3s'`)
    const { missing, has_role } = await inspect(client)
    await client.query(CREATE_HISTORY)
    for (const { name, text, sha256 } of missing) {
      await client.query(text)
      await client.query('insert into orders_migrations.applied (name, sha256) values ($1, $2)', [
        name,
        sha256,
      ])
    }
    const password = has_role ? undefined : randomBytes(24).toString('hex')
    if (password) await client.query(createRole(password))
    await client.query(GRANTS)
    await client.query('commit')
    return { applied: missing.map(({ name }) => name), password }
  } catch (err) {
    await client.query('rollback')
    throw err
  }
}

function readSettings() {
  const env = parseEnv(readFileSync(VARS, 'utf8'))
  if (!env.SUPABASE_DB_URL) throw new Error('SUPABASE_DB_URL is missing in api/.dev.vars.')
  let url
  try {
    url = new URL(env.SUPABASE_DB_URL)
  } catch {
    // Without the original error, which quotes the password.
    throw new Error('SUPABASE_DB_URL is not a valid address. Encode the symbols of its password.')
  }
  const project = new URL(env.SUPABASE_URL).hostname.split('.')[0]
  if (!url.username.endsWith(`.${project}`) && url.hostname !== `db.${project}.supabase.co`) {
    throw new Error('SUPABASE_DB_URL and SUPABASE_URL are not of the same project.')
  }
  return { env, url }
}

function writeInstallSql() {
  mkdirSync(join(ROOT, '.dev-db'), { recursive: true })
  writeFileSync(INSTALL_SQL, installSql(randomBytes(24).toString('hex')), { mode: 0o600 })
  console.log(`Written: ${INSTALL_SQL}\nIt has a password: do not share it.`)
}

function writeUpdateSql(name) {
  mkdirSync(join(ROOT, '.dev-db'), { recursive: true })
  writeFileSync(UPDATE_SQL, updateSql(name))
  console.log(`Written: ${UPDATE_SQL}`)
}

/** Without connecting: `npm run dev` will say whether it works. */
function saveConnection(host) {
  if (!/^[a-z0-9-]+\.pooler\.supabase\.com$/.test(host ?? '')) {
    throw new Error('The host must be like aws-0-eu-west-1.pooler.supabase.com')
  }
  const env = parseEnv(readFileSync(VARS, 'utf8'))
  if (env.ORDERS_DATABASE_URL) throw new Error('ORDERS_DATABASE_URL is already in api/.dev.vars.')
  const password = /password '([0-9a-f]+)'/.exec(readFileSync(INSTALL_SQL, 'utf8'))[1]
  const project = new URL(env.SUPABASE_URL).hostname.split('.')[0]
  appendFileSync(
    VARS,
    `\nORDERS_DATABASE_URL=postgresql://orders_api.${project}:${password}@${host}:5432/postgres?sslmode=require\n`,
  )
  rmSync(INSTALL_SQL)
  console.log('Saved ORDERS_DATABASE_URL in api/.dev.vars')
}

async function main(command, argument) {
  if (command === 'sql') return argument ? writeUpdateSql(argument) : writeInstallSql()
  if (command === 'connect') return saveConnection(argument)
  if (command !== 'check' && command !== 'apply') throw new Error('Use: check | apply | sql | connect')
  const { env, url } = readSettings()
  const client = new pg.Client({
    host: url.hostname,
    port: Number(url.port || 5432),
    user: decodeURIComponent(url.username),
    password: decodeURIComponent(url.password),
    database: url.pathname.slice(1) || 'postgres',
    // Encrypted. The certificate is not checked, because Supabase signs it with its own authority.
    ssl: { rejectUnauthorized: false },
    connectionTimeoutMillis: 10_000,
  })
  await client.connect()
  try {
    if (command === 'check') {
      await client.query('begin read only')
      const { missing, ...state } = await inspect(client)
      await client.query('rollback')
      console.log(state)
      console.log('Missing migrations:', missing.map(({ name }) => name))
      return
    }
    const { applied, password } = await install(client)
    console.log('Applied:', applied)
    if (password) {
      const own = new URL(url)
      own.username = url.username.replace(/^[^.]+/, 'orders_api')
      own.password = password
      own.searchParams.set('sslmode', 'require')
      appendFileSync(VARS, `\nORDERS_DATABASE_URL=${own}\n`)
      console.log('Saved ORDERS_DATABASE_URL in api/.dev.vars')
    } else if (!env.ORDERS_DATABASE_URL) {
      console.log('The role orders_api already existed, and ORDERS_DATABASE_URL is missing.')
    }
  } finally {
    await client.end()
  }
}

if (import.meta.main) {
  main(process.argv[2], process.argv[3]).catch((err) => {
    console.error(`supabase-db: ${err.message}`)
    process.exit(1)
  })
}
