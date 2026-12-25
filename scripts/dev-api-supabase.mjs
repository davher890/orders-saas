#!/usr/bin/env node
// Starts the API against the real Supabase project of api/.dev.vars: accounts and database.
// What is done with it stays there. To try things without touching it: npm run dev:local
//
// Usage: npm run dev     (in api/, after node scripts/supabase-db.mjs apply)
import { spawn } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { parseEnv } from 'node:util'

const API = join(import.meta.dirname, '../api')
let url
try {
  url = parseEnv(readFileSync(join(API, '.dev.vars'), 'utf8')).ORDERS_DATABASE_URL
} catch {
  // Said below.
}
if (!url) {
  console.error('dev: ORDERS_DATABASE_URL is missing in api/.dev.vars. See api/README.md')
  process.exit(1)
}

console.log('Using the real Supabase project: accounts and orders are saved there.')
const wrangler = spawn(
  process.execPath,
  [join(API, 'node_modules/wrangler/bin/wrangler.js'), 'dev', ...process.argv.slice(2)],
  {
    cwd: API,
    stdio: 'inherit',
    // Takes the place of the local database of wrangler.jsonc.
    env: { ...process.env, CLOUDFLARE_HYPERDRIVE_LOCAL_CONNECTION_STRING_HYPERDRIVE: url },
  },
)
// Ctrl+C reaches Wrangler by itself. This process waits for it to finish.
process.on('SIGINT', () => {})
process.on('SIGTERM', () => wrangler.kill())
wrangler.on('exit', (code) => process.exit(code ?? 1))
