import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { asManager } from './lock'
import { assertProduct, assertSection } from './menu'
import type { ProductEnglish } from './validation'

export function translateSection(
  db: Db,
  staff: Staff,
  { id, name_en }: { id: string; name_en: string | null },
) {
  return asManager(db, staff, async (tx) => {
    await assertSection(tx, staff, id)
    await tx.execute(sql`
      update orders.menu_sections set name_en = ${name_en}
      where id = ${id} and merchant_id = ${staff.merchantId}`)
    return { id }
  })
}

/**
 * Saves the English texts of a product, all together. The version is the one that was translated:
 * if somebody has changed the Spanish since, they could no longer match.
 */
export function translateProduct(db: Db, staff: Staff, input: ProductEnglish) {
  const { id, version, name_en, description_en } = input
  return asManager(db, staff, async (tx) => {
    await assertProduct(tx, staff, id)
    const updated = await queryRows(
      tx,
      sql`
        update orders.products set name_en = ${name_en}, description_en = ${description_en}
        where id = ${id} and merchant_id = ${staff.merchantId} and version = ${version}
        returning id`,
    )
    if (updated.length === 0) throw new ApiError(409, 'product_changed')
    await tx.execute(sql`
      update orders.option_groups g set name_en = x.name_en
      from jsonb_to_recordset(${JSON.stringify(input.option_groups)}::jsonb)
        as x (id uuid, name_en text)
      where g.id = x.id and g.product_id = ${id} and g.merchant_id = ${staff.merchantId}`)
    await tx.execute(sql`
      update orders.options o set name_en = x.name_en
      from jsonb_to_recordset(${JSON.stringify(input.options)}::jsonb) as x (id uuid, name_en text),
        orders.option_groups g
      where o.id = x.id and g.id = o.option_group_id and g.merchant_id = o.merchant_id
        and g.product_id = ${id} and o.merchant_id = ${staff.merchantId}`)
    return { id }
  })
}
