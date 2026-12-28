import { sql, type SQL } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { isValidPrice } from '../currency'
import { queryRows, type Db } from '../db/client'
import { ApiError } from '../errors'
import { asManager, readCurrency } from './lock'
import type { ProductInput } from './validation'

const MAX_SECTIONS = 50
const MAX_PRODUCTS = 500
/** What fits in an integer of Postgres, which is how the price of an ordered item is stored. */
const MAX_UNIT_CENTS = 2_147_483_647

/** The whole menu, including what is retired or sold out. */
export async function readManagedMenu(db: Db, staff: Staff) {
  const sections = await queryRows<{
    id: string
    name: string
    name_en: string | null
    is_active: boolean
    products: (Omit<ProductInput, 'section_id' | 'version' | 'currency'> & {
      version: number
      name_en: string | null
      description_en: string | null
      photo_id: string | null
      is_available: boolean
      is_active: boolean
    })[]
  }>(
    db,
    sql`
      select s.id, s.name_es as name, s.name_en, s.is_active, coalesce(p.products, '[]') as products
      from orders.menu_sections s
      left join lateral (
        select jsonb_agg(jsonb_build_object(
            'id', p.id, 'version', p.version, 'name', p.name_es, 'description', p.description_es,
            'name_en', p.name_en, 'description_en', p.description_en,
            'photo_id', (
              select f.id from orders.product_photos f
              where f.product_id = p.id and f.merchant_id = p.merchant_id),
            'category', p.category, 'station', p.station, 'price_cents', p.price_cents,
            'allergens', p.allergens, 'is_available', p.is_available, 'is_active', p.is_active,
            'option_groups', coalesce(g.groups, '[]')) order by p.position, p.id) as products
        from orders.products p
        left join lateral (
          select jsonb_agg(jsonb_build_object(
              'id', g.id, 'name', g.name_es, 'name_en', g.name_en,
              'min_choices', g.min_choices, 'max_choices', g.max_choices,
              'options', coalesce(o.options, '[]')) order by g.position, g.id) as groups
          from orders.option_groups g
          left join lateral (
            select jsonb_agg(jsonb_build_object(
                'id', o.id, 'name', o.name_es, 'name_en', o.name_en,
                'price_delta_cents', o.price_delta_cents,
                'allergens', o.allergens, 'is_available', o.is_available)
                order by o.position, o.id) as options
            from orders.options o
            where o.option_group_id = g.id and o.merchant_id = g.merchant_id
          ) o on true
          where g.product_id = p.id and g.merchant_id = p.merchant_id
        ) g on true
        where p.menu_section_id = s.id and p.merchant_id = s.merchant_id
      ) p on true
      where s.merchant_id = ${staff.merchantId}
      order by s.position, s.id`,
  )
  return { currency: staff.currency, sections }
}

/** Creates the section, at the end, or renames it, which drops its old English name. */
export function saveSection(db: Db, staff: Staff, { id, name }: { id: string; name: string }) {
  return asManager(db, staff, async (tx) => {
    const renamed = await queryRows(
      tx,
      sql`
        update orders.menu_sections set name_es = ${name},
          name_en = case when name_es = ${name} then name_en end
        where id = ${id} and merchant_id = ${staff.merchantId} returning id`,
    )
    if (renamed.length > 0) return { id }

    const [sections] = await queryRows<{ n: number }>(
      tx,
      sql`
        select count(*)::int as n from orders.menu_sections
        where merchant_id = ${staff.merchantId}`,
    )
    if (sections!.n >= MAX_SECTIONS) throw new ApiError(409, 'too_many_sections')
    const created = await queryRows(
      tx,
      sql`
        insert into orders.menu_sections (id, merchant_id, name_es, position)
        select ${id}::uuid, ${staff.merchantId}::uuid, ${name}::text, coalesce(max(position), 0) + 1
        from orders.menu_sections where merchant_id = ${staff.merchantId}
        on conflict (id) do nothing returning id`,
    )
    if (created.length === 0) throw new ApiError(409, 'request_conflict')
    return { id }
  })
}

/** Its products are hidden with it, and come back with it. */
export function retireSection(db: Db, staff: Staff, id: string) {
  return asManager(db, staff, async (tx) => {
    await assertSection(tx, staff, id)
    await tx.execute(sql`
      update orders.menu_sections set is_active = false
      where id = ${id} and merchant_id = ${staff.merchantId}`)
    return { id }
  })
}

export function restoreSection(db: Db, staff: Staff, id: string) {
  return asManager(db, staff, async (tx) => {
    await assertSection(tx, staff, id)
    await tx.execute(sql`
      update orders.menu_sections set is_active = true, position = (
        select max(position) + 1 from orders.menu_sections where merchant_id = ${staff.merchantId})
      where id = ${id} and merchant_id = ${staff.merchantId} and not is_active`)
    return { id }
  })
}

export function sortSections(db: Db, staff: Staff, ids: string[]): Promise<void> {
  return asManager(db, staff, async (tx) => {
    await assertSameIds(
      tx,
      ids,
      sql`
        select id from orders.menu_sections where merchant_id = ${staff.merchantId} and is_active`,
    )
    await tx.execute(sql`
      update orders.menu_sections s set position = x.position
      from unnest(${sql.param(ids)}::uuid[]) with ordinality as x (id, position)
      where s.id = x.id and s.merchant_id = ${staff.merchantId} and s.is_active`)
  })
}

export function sortProducts(
  db: Db,
  staff: Staff,
  { sectionId, ids }: { sectionId: string; ids: string[] },
): Promise<void> {
  return asManager(db, staff, async (tx) => {
    await assertSection(tx, staff, sectionId)
    await assertSameIds(
      tx,
      ids,
      sql`
        select id from orders.products
        where merchant_id = ${staff.merchantId} and menu_section_id = ${sectionId} and is_active`,
    )
    await tx.execute(sql`
      update orders.products p set position = x.position
      from unnest(${sql.param(ids)}::uuid[]) with ordinality as x (id, position)
      where p.id = x.id and p.merchant_id = ${staff.merchantId}
        and p.menu_section_id = ${sectionId} and p.is_active`)
  })
}

/** A list with something missing or added since it was read would leave the order half done. */
async function assertSameIds(tx: Db, ids: string[], current: SQL): Promise<void> {
  const rows = await queryRows<{ id: string }>(tx, current)
  const sent = new Set(ids)
  if (rows.length !== sent.size || rows.some((row) => !sent.has(row.id))) {
    throw new ApiError(409, 'menu_changed')
  }
}

export async function assertSection(tx: Db, staff: Staff, id: string): Promise<void> {
  const found = await queryRows(
    tx,
    sql`select 1 from orders.menu_sections where id = ${id} and merchant_id = ${staff.merchantId}`,
  )
  if (found.length === 0) throw new ApiError(404, 'section_not_found')
}

/**
 * Saves a product with all its options. Without a version it creates it, and with one it edits
 * it only if nobody else has done so since. What is sold out is kept, and so are
 * the English texts, except those whose Spanish has changed: showing the old one would be worse than
 * showing Spanish.
 */
export function saveProduct(db: Db, staff: Staff, product: ProductInput & { id: string }) {
  return asManager(db, staff, async (tx) => {
    const [current] = await queryRows<{ version: number }>(
      tx,
      sql`
        select version from orders.products
        where id = ${product.id} and merchant_id = ${staff.merchantId}`,
    )
    // A retry of the creation.
    if (product.version === null && current) return { id: product.id, version: current.version }
    if (product.version !== null && !current) throw new ApiError(404, 'product_not_found')
    await assertPrices(tx, staff, product)

    // A product can stay in a retired section, but not enter one.
    const section = await queryRows(
      tx,
      sql`
        select 1 from orders.menu_sections s
        where s.id = ${product.section_id} and s.merchant_id = ${staff.merchantId}
          and (s.is_active or exists (
            select 1 from orders.products p
            where p.id = ${product.id} and p.merchant_id = ${staff.merchantId}
              and p.menu_section_id = s.id))`,
    )
    if (section.length === 0) throw new ApiError(404, 'section_not_found')

    const version =
      product.version === null
        ? await insertProduct(tx, staff, product)
        : await updateProduct(tx, staff, product, product.version)
    await saveOptions(tx, staff, product)
    return { id: product.id, version }
  })
}

/** With the merchant locked, so that its currency cannot change before the prices are saved. */
async function assertPrices(tx: Db, staff: Staff, product: ProductInput): Promise<void> {
  const currency = await readCurrency(tx, staff)
  if (product.currency && product.currency !== currency) {
    throw new ApiError(409, 'currency_changed')
  }
  const deltas = product.option_groups.map((group) =>
    group.options.map((option) => option.price_delta_cents),
  )
  const areValid = [product.price_cents, ...deltas.flat()].every((cents) =>
    isValidPrice(cents, currency),
  )
  // The dearest unit that can be ordered: in each group, as many of the dearest as it admits.
  const dearest = deltas.reduce(
    (total, group, i) =>
      group
        .toSorted((a, b) => b - a)
        .slice(0, product.option_groups[i]!.max_choices)
        .reduce((sum, cents) => sum + cents, total),
    product.price_cents,
  )
  if (!areValid || dearest > MAX_UNIT_CENTS) throw new ApiError(400, 'invalid_request')
}

async function insertProduct(tx: Db, staff: Staff, product: ProductInput & { id: string }) {
  const [products] = await queryRows<{ n: number }>(
    tx,
    sql`select count(*)::int as n from orders.products where merchant_id = ${staff.merchantId}`,
  )
  if (products!.n >= MAX_PRODUCTS) throw new ApiError(409, 'too_many_products')
  const [created] = await queryRows<{ version: number }>(
    tx,
    sql`
      insert into orders.products (id, merchant_id, menu_section_id, category, station,
        name_es, description_es, price_cents, allergens, position)
      select ${product.id}::uuid, ${staff.merchantId}::uuid, ${product.section_id}::uuid,
        ${product.category}::text, ${product.station}::text, ${product.name}::text,
        ${product.description}::text, ${product.price_cents}::integer,
        ${sql.param(product.allergens)}::text[], coalesce(max(position), 0) + 1
      from orders.products
      where merchant_id = ${staff.merchantId} and menu_section_id = ${product.section_id}
      on conflict (id) do nothing returning version`,
  )
  if (!created) throw new ApiError(409, 'request_conflict')
  return created.version
}

async function updateProduct(
  tx: Db,
  staff: Staff,
  product: ProductInput & { id: string },
  version: number,
) {
  // In another section it goes to the end.
  const [updated] = await queryRows<{ version: number }>(
    tx,
    sql`
      update orders.products p set
        position = case when p.menu_section_id = ${product.section_id} then p.position else (
          select coalesce(max(o.position), 0) + 1 from orders.products o
          where o.merchant_id = ${staff.merchantId}
            and o.menu_section_id = ${product.section_id}) end,
        menu_section_id = ${product.section_id}, category = ${product.category},
        station = ${product.station},
        name_en = case when p.name_es = ${product.name} then p.name_en end,
        name_es = ${product.name},
        description_en = case
          when p.description_es = ${product.description} then p.description_en end,
        description_es = ${product.description}, price_cents = ${product.price_cents},
        allergens = ${sql.param(product.allergens)}::text[], version = p.version + 1
      where p.id = ${product.id} and p.merchant_id = ${staff.merchantId}
        and p.version = ${version}
      returning version`,
  )
  if (!updated) throw new ApiError(409, 'product_changed')
  return updated.version
}

/** Leaves the product with exactly these groups and options, which keep their ids. */
async function saveOptions(
  tx: Db,
  staff: Staff,
  { id: productId, option_groups }: ProductInput & { id: string },
): Promise<void> {
  const groups = option_groups.map(({ options: _, ...group }, i) => ({ ...group, position: i + 1 }))
  const options = option_groups.flatMap((group) =>
    group.options.map((option, i) => ({
      ...option,
      option_group_id: group.id,
      position: i + 1,
    })),
  )
  await tx.execute(sql`
    delete from orders.option_groups
    where product_id = ${productId} and merchant_id = ${staff.merchantId}
      and id <> all(${sql.param(groups.map((group) => group.id))}::uuid[])`)
  await tx.execute(sql`
    delete from orders.options o using orders.option_groups g
    where g.id = o.option_group_id and g.merchant_id = o.merchant_id
      and g.product_id = ${productId} and g.merchant_id = ${staff.merchantId}
      and o.id <> all(${sql.param(options.map((option) => option.id))}::uuid[])`)

  const savedGroups = await queryRows(
    tx,
    sql`
      insert into orders.option_groups as g
        (id, merchant_id, product_id, name_es, min_choices, max_choices, position)
      select x.id, ${staff.merchantId}::uuid, ${productId}::uuid, x.name, x.min_choices,
        x.max_choices, x.position
      from jsonb_to_recordset(${JSON.stringify(groups)}::jsonb)
        as x (id uuid, name text, min_choices integer, max_choices integer, position integer)
      on conflict (id) do update set name_es = excluded.name_es,
        name_en = case when g.name_es = excluded.name_es then g.name_en end,
        min_choices = excluded.min_choices, max_choices = excluded.max_choices,
        position = excluded.position
      where g.merchant_id = excluded.merchant_id and g.product_id = excluded.product_id
      returning g.id`,
  )
  // One that is missing has the id of something of another product, group or merchant. This must
  // come before the options, which need their group.
  if (savedGroups.length < groups.length) throw new ApiError(409, 'request_conflict')
  const savedOptions = await queryRows(
    tx,
    sql`
      insert into orders.options as o
        (id, merchant_id, option_group_id, name_es, price_delta_cents, allergens, position)
      select x.id, ${staff.merchantId}::uuid, x.option_group_id, x.name, x.price_delta_cents,
        x.allergens, x.position
      from jsonb_to_recordset(${JSON.stringify(options)}::jsonb)
        as x (id uuid, option_group_id uuid, name text, price_delta_cents integer,
              allergens text[], position integer)
      on conflict (id) do update set name_es = excluded.name_es,
        name_en = case when o.name_es = excluded.name_es then o.name_en end,
        price_delta_cents = excluded.price_delta_cents, allergens = excluded.allergens,
        position = excluded.position
      where o.merchant_id = excluded.merchant_id and o.option_group_id = excluded.option_group_id
      returning o.id`,
  )
  if (savedOptions.length < options.length) throw new ApiError(409, 'request_conflict')
}

export function retireProduct(db: Db, staff: Staff, id: string) {
  return asManager(db, staff, async (tx) => {
    await assertProduct(tx, staff, id)
    await tx.execute(sql`
      update orders.products set is_active = false
      where id = ${id} and merchant_id = ${staff.merchantId}`)
    return { id }
  })
}

export function restoreProduct(db: Db, staff: Staff, id: string) {
  return asManager(db, staff, async (tx) => {
    await assertProduct(tx, staff, id)
    await tx.execute(sql`
      update orders.products p set is_active = true, position = (
        select max(o.position) + 1 from orders.products o
        where o.merchant_id = p.merchant_id and o.menu_section_id = p.menu_section_id)
      where p.id = ${id} and p.merchant_id = ${staff.merchantId} and not p.is_active`)
    return { id }
  })
}

export async function assertProduct(tx: Db, staff: Staff, id: string): Promise<void> {
  const found = await queryRows(
    tx,
    sql`select 1 from orders.products where id = ${id} and merchant_id = ${staff.merchantId}`,
  )
  if (found.length === 0) throw new ApiError(404, 'product_not_found')
}

type Availability = { id: string; isAvailable: boolean }

// Selling out does not lock the merchant: it is urgent, and saving a product never changes it.
export async function setProductAvailability(
  db: Db,
  staff: Staff,
  { id, isAvailable }: Availability,
): Promise<void> {
  const updated = await queryRows(
    db,
    sql`
      update orders.products set is_available = ${isAvailable}
      where id = ${id} and merchant_id = ${staff.merchantId} returning id`,
  )
  if (updated.length === 0) throw new ApiError(404, 'product_not_found')
}

export async function setOptionAvailability(
  db: Db,
  staff: Staff,
  { id, isAvailable }: Availability,
): Promise<void> {
  const updated = await queryRows(
    db,
    sql`
      update orders.options set is_available = ${isAvailable}
      where id = ${id} and merchant_id = ${staff.merchantId} returning id`,
  )
  if (updated.length === 0) throw new ApiError(404, 'option_not_found')
}
