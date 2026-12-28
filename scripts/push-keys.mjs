#!/usr/bin/env node
// Creates the pair of keys that signs the alerts sent to the phones of the staff (VAPID). The
// private key is never shown.
//
// Usage: node scripts/push-keys.mjs local        saves both in api/.dev.vars
//        node scripts/push-keys.mjs production   saves the private one as a secret of the
//                                                published Worker, and the public one in
//                                                api/wrangler.jsonc, to be published with it
//
// With other keys, every phone has to turn the alerts on again. So production refuses to change
// them unless --replace is added.
import { spawnSync } from 'node:child_process'
import { generateKeyPairSync } from 'node:crypto'
import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

const API = join(import.meta.dirname, '../api')

function createKeys() {
  const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' })
  const { x, y, d } = privateKey.export({ format: 'jwk' })
  const point = Buffer.concat([Buffer.of(4), Buffer.from(x, 'base64url'), Buffer.from(y, 'base64url')])
  return { publicKey: point.toString('base64url'), privateKey: d }
}

function saveLocal() {
  const path = join(API, '.dev.vars')
  const { publicKey, privateKey } = createKeys()
  const saved = existsSync(path) ? readFileSync(path, 'utf8') : ''
  // Everything else stays as it is.
  let kept = saved.replace(/^[ \t]*(export[ \t]+)?VAPID_(PUBLIC|PRIVATE)_KEY[ \t]*=.*(\r?\n|$)/gm, '')
  if (kept !== '' && !kept.endsWith('\n')) kept += '\n'
  writeFileSync(path, `${kept}VAPID_PUBLIC_KEY=${publicKey}\nVAPID_PRIVATE_KEY=${privateKey}\n`, {
    mode: 0o600,
  })
  console.log('Keys saved in api/.dev.vars. Restart the API to use them.')
}

function saveProduction(replace) {
  const path = join(API, 'wrangler.jsonc')
  const config = readFileSync(path, 'utf8')
  const start = config.indexOf('"production": {')
  const found = /"VAPID_PUBLIC_KEY": "([^"]*)"/.exec(config.slice(start))
  if (start < 0 || !found) throw new Error('VAPID_PUBLIC_KEY is not in env.production of wrangler.jsonc')
  if (found[1] !== '' && !replace) {
    throw new Error('there are keys already. With others, every phone must turn the alerts on again: add --replace')
  }
  const { publicKey, privateKey } = createKeys()
  const wrangler = join(API, 'node_modules/wrangler/bin/wrangler.js')
  const { status } = spawnSync(
    process.execPath,
    [wrangler, 'secret', 'put', 'VAPID_PRIVATE_KEY', '--env', 'production'],
    { cwd: API, input: privateKey, stdio: ['pipe', 'inherit', 'inherit'] },
  )
  if (status !== 0) throw new Error('the secret was not saved, so nothing has changed')
  const at = start + found.index
  writeFileSync(
    path,
    `${config.slice(0, at)}"VAPID_PUBLIC_KEY": "${publicKey}"${config.slice(at + found[0].length)}`,
  )
  console.log('Public key written in api/wrangler.jsonc. Commit it and publish: npm run deploy (in api/)')
}

const [mode, ...options] = process.argv.slice(2)
const replace = options.length === 1 && options[0] === '--replace'
try {
  if (mode === 'local' && options.length === 0) saveLocal()
  else if (mode === 'production' && (options.length === 0 || replace)) saveProduction(replace)
  else throw new Error('usage: node scripts/push-keys.mjs local | production [--replace]')
} catch (err) {
  console.error(`push-keys: ${err.message}`)
  process.exit(1)
}
