import type { MenuProduct } from './menu'
import type { OrderRequest } from './validation'

export type MenuChange = {
  product_id: string
  reason: 'unavailable' | 'price_changed' | 'options_changed'
}

/**
 * Prices the cart with the current menu. `changes` lists the products that cannot be ordered
 * as requested; the items and the total are only meaningful when it is empty.
 */
export function priceCart(cart: OrderRequest['items'], products: MenuProduct[]) {
  const productsById = new Map(products.map((product) => [product.id, product]))
  const changes = new Map<string, MenuChange>()

  const items = cart.flatMap((line, position) => {
    const product = productsById.get(line.product_id)
    if (!product?.isAvailable) {
      changes.set(line.product_id, { product_id: line.product_id, reason: 'unavailable' })
      return []
    }
    const chosen = chooseOptions(product, line.option_ids)
    if (!chosen) {
      changes.set(product.id, { product_id: product.id, reason: 'options_changed' })
      return []
    }
    const supplements = chosen.reduce((sum, option) => sum + option.priceDeltaCents, 0)
    return [
      {
        product,
        position,
        quantity: line.quantity,
        notes: line.notes,
        unitPriceCents: product.priceCents + supplements,
        options: chosen,
      },
    ]
  })

  return {
    items,
    totalCents: items.reduce((sum, item) => sum + item.unitPriceCents * item.quantity, 0),
    changes: [...changes.values()],
  }
}

/** The chosen options, or null if they do not fit the product's current option groups. */
function chooseOptions(product: MenuProduct, optionIds: string[]) {
  const wanted = new Set(optionIds)
  const chosen = []
  for (const group of product.optionGroups) {
    const picked = group.options.filter((option) => wanted.has(option.id))
    if (picked.length < group.minChoices || picked.length > group.maxChoices) return null
    if (picked.some((option) => !option.isAvailable)) return null
    chosen.push(...picked.map((option) => ({ ...option, groupName: group.nameEs })))
  }
  // An option that was not found is gone or belongs to another product.
  return chosen.length === wanted.size ? chosen : null
}
