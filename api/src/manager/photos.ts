import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { asManager } from './lock'
import { assertProduct } from './menu'
import type { PhotoInput } from './validation'

/** Replaces the photo of the product, if it had one. Repeating it changes nothing. */
export function savePhoto(db: Db, staff: Staff, { productId, id, image }: PhotoInput) {
  return asManager(db, staff, async (tx) => {
    await assertProduct(tx, staff, productId)
    await tx.execute(sql`
      delete from orders.product_photos
      where product_id = ${productId} and merchant_id = ${staff.merchantId} and id <> ${id}`)
    await tx.execute(sql`
      insert into orders.product_photos (id, merchant_id, product_id, image)
      values (${id}, ${staff.merchantId}, ${productId}, decode(${image}, 'base64'))
      on conflict (id) do nothing`)
    const saved = await queryRows(
      tx,
      sql`
        select 1 from orders.product_photos
        where id = ${id} and product_id = ${productId} and merchant_id = ${staff.merchantId}`,
    )
    // The id is of the photo of another product.
    if (saved.length === 0) throw new ApiError(409, 'request_conflict')
    return { photo_id: id }
  })
}

export function deletePhoto(db: Db, staff: Staff, productId: string): Promise<void> {
  return asManager(db, staff, async (tx) => {
    await assertProduct(tx, staff, productId)
    await tx.execute(sql`
      delete from orders.product_photos
      where product_id = ${productId} and merchant_id = ${staff.merchantId}`)
  })
}
