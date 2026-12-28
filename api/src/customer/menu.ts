import { and, asc, eq, inArray, sql } from 'drizzle-orm'
import { isoDate, queryRows, type Db } from '../db/client'
import {
  diningTables,
  menuSections,
  merchants,
  optionGroups,
  options,
  products,
} from '../db/schema'
import { ApiError } from '../errors'

export async function readMenu(db: Db, qrToken: string) {
  const [table] = await db
    .select({
      merchantId: diningTables.merchantId,
      label: diningTables.label,
      merchantName: merchants.name,
      currency: merchants.currency,
    })
    .from(diningTables)
    .innerJoin(merchants, eq(merchants.id, diningTables.merchantId))
    .where(and(eq(diningTables.qrToken, qrToken), eq(diningTables.isActive, true)))
  if (!table) throw new ApiError(404, 'table_not_found')

  const ordering = await readOrdering(db, table.merchantId)
  const sections = await db.query.menuSections.findMany({
    where: and(eq(menuSections.merchantId, table.merchantId), eq(menuSections.isActive, true)),
    orderBy: [asc(menuSections.position), asc(menuSections.id)],
    with: {
      products: {
        where: eq(products.isActive, true),
        orderBy: [asc(products.position), asc(products.id)],
        with: { ...withOptions, photo: { columns: { id: true } } },
      },
    },
  })

  return {
    merchant: { name: table.merchantName, currency: table.currency },
    table: { label: table.label },
    accepting_orders: ordering.accepting,
    orders_paused_until: ordering.pausedUntil,
    sections: sections
      .filter((section) => section.products.length > 0)
      .map((section) => ({
        id: section.id,
        name: { es: section.nameEs, en: section.nameEn },
        products: section.products.map((product) => ({
          id: product.id,
          name: { es: product.nameEs, en: product.nameEn },
          description: { es: product.descriptionEs, en: product.descriptionEn },
          category: product.category,
          price_cents: product.priceCents,
          allergens: product.allergens,
          is_available: product.isAvailable,
          photo_id: product.photo?.id ?? null,
          option_groups: product.optionGroups.map((group) => ({
            id: group.id,
            name: { es: group.nameEs, en: group.nameEn },
            min_choices: group.minChoices,
            max_choices: group.maxChoices,
            options: group.options.map((option) => ({
              id: option.id,
              name: { es: option.nameEs, en: option.nameEn },
              price_delta_cents: option.priceDeltaCents,
              allergens: option.allergens,
              is_available: option.isAvailable,
            })),
          })),
        })),
      })),
  }
}

/** The JPEG of a product. Its id is only known from a menu, and whoever has it may see it. */
export async function readPhoto(db: Db, id: string): Promise<Buffer> {
  const [photo] = await queryRows<{ image: Buffer }>(
    db,
    sql`select image from orders.product_photos where id = ${id}`,
  )
  if (!photo) throw new ApiError(404, 'photo_not_found')
  return photo.image
}

/**
 * Orders are accepted only while a waiter or manager is on shift to confirm them, and the staff
 * has not paused them. `pausedUntil` is null when they are not paused.
 */
export async function readOrdering(
  db: Db,
  merchantId: string,
): Promise<{ accepting: boolean; pausedUntil: string | null }> {
  const [row] = await queryRows<{ paused_until: string | null; on_shift: boolean }>(
    db,
    sql`
      select case when m.orders_paused_until > now() then m.orders_paused_until end as paused_until,
        exists (
          select 1 from orders.staff_members sm
          where sm.merchant_id = m.id and sm.role in ('waiter', 'manager') and sm.is_active
            and sm.on_shift_since is not null
        ) as on_shift
      from orders.merchants m where m.id = ${merchantId}`,
  )
  const pausedUntil = isoDate(row?.paused_until ?? null)
  return { accepting: (row?.on_shift ?? false) && !pausedUntil, pausedUntil }
}

export type MenuProduct = Awaited<ReturnType<typeof findProducts>>[number]

/** The merchant's products that are on the menu, including sold-out ones. */
export async function findProducts(db: Db, merchantId: string, ids: string[]) {
  const found = await db.query.products.findMany({
    where: and(
      eq(products.merchantId, merchantId),
      inArray(products.id, ids),
      eq(products.isActive, true),
    ),
    with: { section: { columns: { isActive: true } }, ...withOptions },
  })
  return found.filter((product) => product.section.isActive)
}

const withOptions = {
  optionGroups: {
    orderBy: [asc(optionGroups.position), asc(optionGroups.id)],
    with: { options: { orderBy: [asc(options.position), asc(options.id)] } },
  },
}
