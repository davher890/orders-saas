import { and, asc, eq, inArray, isNotNull } from 'drizzle-orm'
import type { Db } from '../db/client'
import {
  diningTables,
  menuSections,
  merchants,
  optionGroups,
  options,
  products,
  staffMembers,
} from '../db/schema'
import { ApiError } from '../errors'

export async function readMenu(db: Db, qrToken: string) {
  const [table] = await db
    .select({
      merchantId: diningTables.merchantId,
      label: diningTables.label,
      merchantName: merchants.name,
    })
    .from(diningTables)
    .innerJoin(merchants, eq(merchants.id, diningTables.merchantId))
    .where(and(eq(diningTables.qrToken, qrToken), eq(diningTables.isActive, true)))
  if (!table) throw new ApiError(404, 'table_not_found')

  const acceptingOrders = await isAcceptingOrders(db, table.merchantId)
  const sections = await db.query.menuSections.findMany({
    where: and(eq(menuSections.merchantId, table.merchantId), eq(menuSections.isActive, true)),
    orderBy: [asc(menuSections.position), asc(menuSections.id)],
    with: {
      products: {
        where: eq(products.isActive, true),
        orderBy: [asc(products.position), asc(products.id)],
        with: withOptions,
      },
    },
  })

  return {
    merchant: { name: table.merchantName },
    table: { label: table.label },
    accepting_orders: acceptingOrders,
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

/** Orders are accepted only while a waiter or manager is on shift to confirm them. */
export async function isAcceptingOrders(db: Db, merchantId: string): Promise<boolean> {
  const onShift = await db
    .select({ id: staffMembers.id })
    .from(staffMembers)
    .where(
      and(
        eq(staffMembers.merchantId, merchantId),
        inArray(staffMembers.role, ['waiter', 'manager']),
        eq(staffMembers.isActive, true),
        isNotNull(staffMembers.onShiftSince),
      ),
    )
    .limit(1)
  return onShift.length > 0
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
