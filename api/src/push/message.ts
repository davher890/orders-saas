import type { Alert } from './alerts'

/** No products, notes or amounts: it is seen on a locked phone. Repeats say how long it has been. */
export function alertMessage(alert: Alert, webUrl: string): string {
  const waiting = alert.notify_count > 1 ? [waitingTime(alert.waiting_seconds)] : []
  const body = [textOf(alert), ...waiting, venueName(alert.merchant_name)]
  return pushMessage(webUrl, alert.id, alert.table_label, body.join(' · '))
}

export const testMessage = (merchantName: string, webUrl: string) =>
  pushMessage(
    webUrl,
    'test',
    'Aviso de prueba',
    `Los avisos llegan a este móvil · ${venueName(merchantName)}`,
  )

const MAX_NAME = 80

/** The API accepts no longer names, but the database does, and a message has a maximum size. */
function venueName(name: string): string {
  const characters = [...name]
  return characters.length <= MAX_NAME ? name : `${characters.slice(0, MAX_NAME - 1).join('')}…`
}

function textOf({ kind, station }: Alert): string {
  if (kind === 'confirm_session') return 'Confirmar mesa'
  if (kind === 'bill') return 'Piden la cuenta'
  return station === 'kitchen' ? 'Llevar de cocina' : 'Llevar de barra'
}

const waitingTime = (seconds: number) =>
  seconds < 60
    ? `espera ${Math.floor(seconds / 10) * 10} s`
    : `espera ${Math.floor(seconds / 60)} min`

/**
 * In the format of Declarative Web Push, which an iPhone shows by itself. The service worker of
 * the app reads the same. With the same tag, a repeat takes the place of the previous one.
 */
const pushMessage = (webUrl: string, tag: string, title: string, body: string) =>
  JSON.stringify({
    web_push: 8030,
    notification: {
      title,
      body,
      lang: 'es',
      dir: 'ltr',
      tag,
      renotify: true,
      navigate: `${webUrl}/entrar`,
      silent: false,
    },
  })
