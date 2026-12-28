import type { Context } from 'hono'
import { z } from 'zod'
import { accountName, merchantName } from '../account/validation'
import { currency, HIGHEST_PRICE_CENTS } from '../currency'
import { id, parse, parseBody, parseId, text } from '../validation'

const areUnique = (values: unknown[]) => new Set(values).size === values.length
const role = z.enum(['manager', 'waiter', 'station'])

const merchantRequest = z.strictObject({ name: merchantName })
/** Only of Google: customers are sent there from our own page. */
const GOOGLE =
  /^(g\.page|goo\.gl|maps\.app\.goo\.gl|share\.google|((www|maps|search)\.)?google\.(com|[a-z]{2}|com?\.[a-z]{2}))$/
const isOfGoogle = (value: string) => {
  const url = URL.parse(value)
  return url?.protocol === 'https:' && !url.port && !url.username && GOOGLE.test(url.hostname)
}
const reviewUrlRequest = z.strictObject({
  google_review_url: text(1, 500).refine(isOfGoogle).nullable(),
})
const currencyRequest = z.strictObject({ currency })
const invitationRequest = z.strictObject({ role })
/** A manager needs an account. */
const newStaffRequest = z.strictObject({ id, name: accountName, role: role.exclude(['manager']) })
const staffRequest = z.strictObject({ role, is_active: z.boolean() })

const label = text(1, 40)
const tablesRequest = z.strictObject({
  labels: z
    .array(label)
    .min(1)
    .max(100)
    .transform((labels) => [...new Set(labels)]),
})
const tableRequest = z.strictObject({ label })
const renewRequest = z.strictObject({ current_qr_token: id })

const menuName = text(1, 80)
/** The limits of the currency are checked when saving, once it is known: see manager/menu.ts. */
const cents = z.int().min(0).max(HIGHEST_PRICE_CENTS)
const allergens = z
  .array(
    z.enum([
      'gluten',
      'crustaceans',
      'eggs',
      'fish',
      'peanuts',
      'soybeans',
      'milk',
      'nuts',
      'celery',
      'mustard',
      'sesame',
      'sulphites',
      'lupin',
      'molluscs',
    ]),
  )
  .refine(areUnique)

const optionGroup = z
  .strictObject({
    id,
    name: menuName,
    min_choices: z.int().min(0),
    max_choices: z.int().min(1),
    options: z
      .array(z.strictObject({ id, name: menuName, price_delta_cents: cents, allergens }))
      .max(30),
  })
  .refine((group) => group.min_choices <= group.max_choices)
  .refine((group) => group.max_choices <= group.options.length)

const productRequest = z.strictObject({
  // Required, even if null: leaving it out must not look like a new product.
  version: z.int().min(1).max(2_147_483_647).nullable(),
  section_id: id,
  name: menuName,
  description: text(0, 500)
    .nullable()
    .transform((description) => description || null),
  category: z.enum(['food', 'drink', 'other']),
  station: z.enum(['kitchen', 'bar']),
  /** The one its prices were typed in. Apps from before there were several do not send it. */
  currency: currency.optional(),
  price_cents: cents,
  allergens,
  option_groups: z
    .array(optionGroup)
    .max(10)
    .refine((groups) => areUnique(groups.map((group) => group.id)))
    .refine((groups) => areUnique(groups.flatMap((group) => group.options.map((o) => o.id)))),
})
export type ProductInput = z.output<typeof productRequest>

/** Null, or nothing written, to show the Spanish one. */
const english = (max: number) =>
  text(0, max)
    .nullable()
    .transform((value) => value || null)
const translations = (max: number) =>
  z
    .array(z.strictObject({ id, name_en: english(80) }))
    .max(max)
    .refine((all) => areUnique(all.map((each) => each.id)))
const sectionEnglishRequest = z.strictObject({ name_en: english(80) })
const productEnglishRequest = z.strictObject({
  version: z.int().min(1).max(2_147_483_647),
  name_en: english(80),
  description_en: english(500),
  option_groups: translations(10),
  options: translations(300),
})
export type ProductEnglish = Awaited<ReturnType<typeof parseProductEnglish>>

const MAX_PHOTO_BYTES = 150 * 1024
const photoRequest = z.strictObject({
  id,
  image: z.base64().refine((image) => {
    const bytes = Buffer.from(image, 'base64')
    // It is served to everybody as a JPEG, so it has to be one.
    return bytes.length <= MAX_PHOTO_BYTES && bytes.subarray(0, 3).equals(Buffer.of(255, 216, 255))
  }),
})
export type PhotoInput = Awaited<ReturnType<typeof parsePhoto>>

const sectionRequest = z.strictObject({ name: menuName })
const orderRequest = z.strictObject({ ids: z.array(id).max(500).refine(areUnique) })
const availabilityRequest = z.strictObject({ is_available: z.boolean() })

// Postgres has no year 0.
const cursor = z.tuple([z.iso.datetime({ precision: 6 }).refine((at) => at > '0001'), id])
const day = z.iso
  .date()
  .refine((day) => day > '0001')
  .optional()
// The week before is read too.
const statsRequest = z.strictObject({ day: day.refine((day) => !day || day > '0002') })
const historyRequest = z.strictObject({
  day,
  cursor: z
    .string()
    .max(200)
    .transform((value) => Buffer.from(value, 'base64url').toString().split('|'))
    .pipe(cursor)
    .optional(),
})
export type HistoryQuery = ReturnType<typeof parseHistory>

export const parseReviewUrl = async (c: Context) =>
  (await parseBody(c, reviewUrlRequest)).google_review_url
export const parseCurrency = async (c: Context) => (await parseBody(c, currencyRequest)).currency
export const parseMerchantName = async (c: Context) => (await parseBody(c, merchantRequest)).name
export const parseRole = async (c: Context) => (await parseBody(c, invitationRequest)).role
export const parseLabels = async (c: Context) => (await parseBody(c, tablesRequest)).labels
export const parseTable = async (c: Context) => ({
  id: parseId(c),
  ...(await parseBody(c, tableRequest)),
})
export const parseRenewal = async (c: Context) => ({
  id: parseId(c),
  current: (await parseBody(c, renewRequest)).current_qr_token,
})
export const parseSection = async (c: Context) => ({
  id: parseId(c),
  ...(await parseBody(c, sectionRequest)),
})
export const parseSectionOrder = async (c: Context) => (await parseBody(c, orderRequest)).ids
export const parseProductOrder = async (c: Context) => ({
  sectionId: parseId(c),
  ...(await parseBody(c, orderRequest)),
})
export const parseProduct = async (c: Context) => ({
  id: parseId(c),
  ...(await parseBody(c, productRequest)),
})
export const parseSectionEnglish = async (c: Context) => ({
  id: parseId(c),
  ...(await parseBody(c, sectionEnglishRequest)),
})
export const parseProductEnglish = async (c: Context) => ({
  id: parseId(c),
  ...(await parseBody(c, productEnglishRequest)),
})
export const parsePhoto = async (c: Context) => ({
  productId: parseId(c),
  ...(await parseBody(c, photoRequest)),
})
export const parseAvailability = async (c: Context) => ({
  id: parseId(c),
  isAvailable: (await parseBody(c, availabilityRequest)).is_available,
})
export const parseNewStaff = (c: Context) => parseBody(c, newStaffRequest)
export const parseStaffChange = async (c: Context) => {
  const id = parseId(c)
  const { role, is_active } = await parseBody(c, staffRequest)
  return { id, role, isActive: is_active }
}

export const parseStatsDay = (c: Context) => parse(statsRequest, c.req.query()).day ?? null

export function parseHistory(c: Context) {
  const { day = null, cursor } = parse(historyRequest, c.req.query())
  return { day, cursor: cursor ? { closedAt: cursor[0], id: cursor[1] } : null }
}
