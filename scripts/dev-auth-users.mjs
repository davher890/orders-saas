#!/usr/bin/env node
// Creates the test staff of supabase/seed.sql in Supabase Auth, with the same ids.
// Only ever touches these six ids; safe to run again. Reads api/.dev.vars and keeps the
// generated passwords in .dev-staff-users.json. Both files are git-ignored.
//
// Usage: node scripts/dev-auth-users.mjs [--new-passwords]
//   --new-passwords  also gives the users that already exist a new password
import { randomBytes } from 'node:crypto'
import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { parseEnv } from 'node:util'

const newPasswords = process.argv.includes('--new-passwords')
const path = (name) => fileURLToPath(new URL(`../${name}`, import.meta.url))
const CREDENTIALS = path('.dev-staff-users.json')

// example.com is reserved, so no email can ever reach anyone.
const STAFF = {
  '90000000-0000-4000-8000-000000000001': 'orders-camarera@example.com',
  '90000000-0000-4000-8000-000000000002': 'orders-encargada@example.com',
  '90000000-0000-4000-8000-000000000003': 'orders-camarero@example.com',
  '90000000-0000-4000-8000-000000000004': 'orders-tablet@example.com',
  '90000000-0000-4000-8000-000000000005': 'orders-otro-camarero@example.com',
  '90000000-0000-4000-8000-000000000006': 'orders-otra-tablet@example.com',
}

const env = parseEnv(readFileSync(path('api/.dev.vars'), 'utf8'))
const users = new URL('/auth/v1/admin/users', env.SUPABASE_URL)
const headers = {
  apikey: env.SUPABASE_SERVICE_ROLE_KEY,
  Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
  'Content-Type': 'application/json',
}
const passwords = existsSync(CREDENTIALS) ? JSON.parse(readFileSync(CREDENTIALS, 'utf8')) : {}

// Saved before it is sent, so that no user ever has a lost password.
function generatePassword(email) {
  passwords[email] = randomBytes(18).toString('base64url')
  writeFileSync(CREDENTIALS, `${JSON.stringify(passwords, null, 2)}\n`, { mode: 0o600 })
  return passwords[email]
}

for (const [id, email] of Object.entries(STAFF)) {
  const found = await fetch(`${users}/${id}`, { headers })
  if (found.ok) {
    // The project has users of another application: never change one that is not ours.
    const user = await found.json()
    if (user.id !== id || user.email !== email) throw new Error(`${id} is not ${email}`)
    if (!newPasswords) {
      console.log(`${email}: already exists`)
      continue
    }
    const changed = await fetch(`${users}/${id}`, {
      method: 'PUT',
      headers,
      body: JSON.stringify({ password: generatePassword(email) }),
    })
    if (!changed.ok) throw new Error(`Could not change ${email}: HTTP ${changed.status}`)
    console.log(`${email}: new password`)
    continue
  }
  if (found.status !== 404) throw new Error(`Could not look up ${email}: HTTP ${found.status}`)

  const created = await fetch(users, {
    method: 'POST',
    headers,
    body: JSON.stringify({ id, email, password: generatePassword(email), email_confirm: true }),
  })
  if (!created.ok) throw new Error(`Could not create ${email}: HTTP ${created.status}`)
  const user = await created.json()
  if (user.id !== id) throw new Error(`${email} was created with another id: ${user.id}`)
  console.log(`${email}: created`)
}
