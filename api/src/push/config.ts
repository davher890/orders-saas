import type { VapidKeys } from './web-push'

/** Undefined if the keys have not been set: the app then offers no alerts, and none is sent. */
export function readVapidKeys(env: Env): VapidKeys | undefined {
  const { VAPID_PUBLIC_KEY: publicKey, VAPID_PRIVATE_KEY: privateKey } = env
  if (!publicKey || !privateKey) return undefined
  return { publicKey, privateKey, subject: env.VAPID_SUBJECT }
}
