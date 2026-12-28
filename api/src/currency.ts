import { z } from 'zod'

/** The same list as in the check of orders.merchants.currency. */
export const CURRENCIES = ['EUR', 'USD', 'MXN', 'COP', 'CLP', 'ARS', 'PEN'] as const
export type Currency = (typeof CURRENCIES)[number]

export const currency = z.enum(CURRENCIES)

/**
 * The highest price of a product or an option. Like every amount, it is in hundredths, even in
 * the currencies that are used without decimals.
 */
const MAX_PRICE_CENTS: Record<Currency, number> = {
  EUR: 100_000,
  USD: 100_000,
  PEN: 500_000,
  MXN: 2_000_000,
  CLP: 100_000_000,
  ARS: 200_000_000,
  COP: 500_000_000,
}
/** For what is checked before knowing the currency. */
export const HIGHEST_PRICE_CENTS = Math.max(...Object.values(MAX_PRICE_CENTS))

const WITHOUT_DECIMALS: ReadonlySet<Currency> = new Set(['CLP', 'COP'])

export const isValidPrice = (cents: number, currency: Currency) =>
  cents <= MAX_PRICE_CENTS[currency] && (cents % 100 === 0 || !WITHOUT_DECIMALS.has(currency))
