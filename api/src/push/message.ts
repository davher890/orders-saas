import type { Alert } from './alerts'

/** Those of the staff app. The table has the same check. */
export const LANGUAGES = ['es', 'en'] as const
export type Language = (typeof LANGUAGES)[number]

const TEXTS = {
  es: {
    confirm: 'Confirmar mesa',
    bill: 'Piden la cuenta',
    kitchen: 'Llevar de cocina',
    bar: 'Llevar de barra',
    waiting: (time: string) => `espera ${time}`,
    testTitle: 'Aviso de prueba',
    testBody: 'Los avisos llegan a este móvil',
  },
  en: {
    confirm: 'Table to confirm',
    bill: 'Bill requested',
    kitchen: 'Pick up from the kitchen',
    bar: 'Pick up from the bar',
    waiting: (time: string) => `waiting ${time}`,
    testTitle: 'Test alert',
    testBody: 'Alerts reach this phone',
  },
} satisfies Record<Language, unknown>

/** No products, notes or amounts: it is seen on a locked phone. Repeats say how long it has been. */
export function alertMessage(alert: Alert, language: Language, webUrl: string): string {
  const texts = TEXTS[language]
  const waiting = alert.notify_count > 1 ? [texts.waiting(timeText(alert.waiting_seconds))] : []
  const body = [texts[textKey(alert)], ...waiting, venueName(alert.merchant_name)]
  return pushMessage(webUrl, language, alert.id, alert.table_label, body.join(' · '))
}

export function testMessage(merchantName: string, language: Language, webUrl: string): string {
  const { testTitle, testBody } = TEXTS[language]
  return pushMessage(webUrl, language, 'test', testTitle, `${testBody} · ${venueName(merchantName)}`)
}

const MAX_NAME = 80

/** The API accepts no longer names, but the database does, and a message has a maximum size. */
function venueName(name: string): string {
  const characters = [...name]
  return characters.length <= MAX_NAME ? name : `${characters.slice(0, MAX_NAME - 1).join('')}…`
}

function textKey({ kind, station }: Alert) {
  if (kind === 'confirm_session') return 'confirm'
  if (kind === 'bill') return 'bill'
  return station === 'kitchen' ? 'kitchen' : 'bar'
}

/** The same in both languages. */
const timeText = (seconds: number) =>
  seconds < 60 ? `${Math.floor(seconds / 10) * 10} s` : `${Math.floor(seconds / 60)} min`

/**
 * In the format of Declarative Web Push, which an iPhone shows by itself. The service worker of
 * the app reads the same. With the same tag, a repeat takes the place of the previous one.
 */
const pushMessage = (
  webUrl: string,
  lang: Language,
  tag: string,
  title: string,
  body: string,
) =>
  JSON.stringify({
    web_push: 8030,
    notification: {
      title,
      body,
      lang,
      dir: 'ltr',
      tag,
      renotify: true,
      navigate: `${webUrl}/login`,
      silent: false,
    },
  })
