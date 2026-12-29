import { randomUUID } from 'node:crypto'
import { afterEach, describe, expect, it } from 'vitest'
import { answer, refusal, useStaffApi, UUID } from './staff-support'
import { newToken } from './support'

const { call, connect, expectConsistent, newMerchant, query, race } = useStaffApi()

afterEach(expectConsistent)

const INVALID = refusal(400, 'invalid_request')
const CHANGED = refusal(409, 'menu_changed')
const CONFLICT = refusal(409, 'request_conflict')

const option = (name: string, price = 0, allergens: string[] = []) => ({
  id: randomUUID() as string,
  name,
  price_delta_cents: price,
  allergens,
})
const group = (name: string, min: number, max: number, ...options: ReturnType<typeof option>[]) => ({
  id: randomUUID() as string,
  name,
  min_choices: min,
  max_choices: max,
  options,
})

/** A merchant with two sections, somebody on shift and one table. */
async function openBar() {
  const bar = await newMerchant()
  await bar.hire('waiter', { onShift: true })
  const manage = (method: string, path: string, body?: unknown) =>
    bar.manager.call(method, `/manager${path}`, body)
  const addSection = async (name: string) => {
    const id = randomUUID()
    expect(answer(await manage('PUT', `/sections/${id}`, { name }))).toEqual([200, { id }])
    return id
  }
  const drinks = await addSection('Bebidas')
  const food = await addSection('Comida')
  const input = (change: object = {}) => ({
    version: null as number | null,
    section_id: drinks,
    name: 'Café',
    description: null as string | null,
    category: 'drink',
    station: 'bar',
    price_cents: 150,
    allergens: [] as string[],
    option_groups: [] as ReturnType<typeof group>[],
    ...change,
  })
  const save = (id: string, body: unknown) => manage('PUT', `/products/${id}`, body)
  const add = async (change: object = {}) => {
    const id = randomUUID()
    expect(answer(await save(id, input(change)))).toEqual([200, { id, version: 1 }])
    return id
  }
  const { created } = (await manage('POST', '/tables', { labels: ['Terraza 1'] })).body
  const qrToken: string = created[0].qr_token
  return {
    ...bar,
    manage,
    addSection,
    drinks,
    food,
    input,
    save,
    add,
    sections: async () => (await manage('GET', '/menu')).body.sections as any[],
    product: async (id: string) =>
      (await manage('GET', '/menu')).body.sections
        .flatMap((section: any) => section.products)
        .find((product: any) => product.id === id),
    publicMenu: async () => (await call('GET', `/v1/t/${qrToken}/menu`)).body.sections as any[],
    order: (productId: string, total: number, optionIds: string[] = []) =>
      call('POST', `/v1/t/${qrToken}/orders`, newToken(), {
        client_request_id: randomUUID(),
        expected_total_cents: total,
        items: [{ product_id: productId, quantity: 1, option_ids: optionIds }],
      }),
  }
}
const names = (list: any[]) => list.map((each) => each.name.es ?? each.name)

describe('sections', () => {
  it('are created at the end, renamed and repeated without creating another', async () => {
    const bar = await openBar()
    for (const name of ['Bebidas', ' Bebidas frías ']) {
      const res = await bar.manage('PUT', `/sections/${bar.drinks}`, { name })
      expect(answer(res)).toEqual([200, { id: bar.drinks }])
    }
    expect(await bar.sections()).toEqual([
      { id: bar.drinks, name: 'Bebidas frías', name_en: null, is_active: true, products: [] },
      { id: bar.food, name: 'Comida', name_en: null, is_active: true, products: [] },
    ])
    for (const body of [{}, { name: ' ' }, { name: 'a'.repeat(81) }, { name: 'A', position: 1 }]) {
      expect(answer(await bar.manage('PUT', `/sections/${randomUUID()}`, body))).toEqual(INVALID)
    }
  })

  it('can be 50, counting the retired ones', async () => {
    const bar = await openBar()
    await query(
      `insert into orders.menu_sections (merchant_id, name_es, is_active)
       select $1, 'Sección', false from generate_series(1, 48)`,
      [bar.id],
    )
    const res = await bar.manage('PUT', `/sections/${randomUUID()}`, { name: 'Una más' })
    expect(answer(res)).toEqual(refusal(409, 'too_many_sections'))
    expect((await bar.manage('PUT', `/sections/${bar.food}`, { name: 'Comidas' })).status).toBe(200)
  })

  it('hide their products while retired, and come back at the end', async () => {
    const bar = await openBar()
    const coffee = await bar.add()
    await bar.add({ section_id: bar.food, name: 'Tapa' })
    for (let i = 0; i < 2; i++) {
      const res = await bar.manage('POST', `/sections/${bar.drinks}/retire`)
      expect(answer(res)).toEqual([200, { id: bar.drinks }])
    }
    expect(names(await bar.publicMenu())).toEqual(['Comida'])
    expect((await bar.order(coffee, 150)).body.changes).toEqual([
      { product_id: coffee, reason: 'unavailable' },
    ])
    expect((await bar.product(coffee)).is_active).toBe(true)
    // It can be edited there, but nothing else can be put in it.
    expect((await bar.save(coffee, bar.input({ version: 1 }))).body.version).toBe(2)
    expect(answer(await bar.save(randomUUID(), bar.input()))).toEqual(
      refusal(404, 'section_not_found'),
    )
    for (let i = 0; i < 2; i++) {
      const res = await bar.manage('POST', `/sections/${bar.drinks}/restore`)
      expect(answer(res)).toEqual([200, { id: bar.drinks }])
    }
    expect(names(await bar.publicMenu())).toEqual(['Comida', 'Bebidas'])
  })

  it('are sorted only with the exact list of the active ones', async () => {
    const bar = await openBar()
    const third = await bar.addSection('Postres')
    await bar.manage('POST', `/sections/${third}/retire`)
    const sort = (...ids: unknown[]) => bar.manage('PUT', '/sections/order', { ids })
    for (const ids of [[], [bar.food], [bar.food, bar.drinks, third], [bar.food, randomUUID()]]) {
      expect(answer(await sort(...ids))).toEqual(CHANGED)
    }
    expect(answer(await sort(bar.food, bar.food))).toEqual(INVALID)
    expect(answer(await sort('x'))).toEqual(INVALID)
    expect(answer(await sort(bar.food, bar.drinks))).toEqual([204, undefined])
    expect((await bar.sections()).filter((s) => s.is_active).map((s) => s.id)).toEqual([
      bar.food,
      bar.drinks,
    ])
  })

  it('refuse an order made before another manager added one', async () => {
    const bar = await openBar()
    const [created, sorted] = await race(
      { table: 'merchants', id: bar.id },
      () => bar.manage('PUT', `/sections/${randomUUID()}`, { name: 'Nueva' }),
      () => bar.manage('PUT', '/sections/order', { ids: [bar.food, bar.drinks] }),
    )
    expect([created.status, answer(sorted)]).toEqual([200, CHANGED])
  })
})

describe('products', () => {
  it('are saved with their options and shown in the menu of the customer', async () => {
    const bar = await openBar()
    const id = randomUUID()
    const milk = option('Con leche', 20, ['milk'])
    const kind = group('Tipo', 1, 1, option('Solo'), milk)
    const extras = group('Extras', 0, 2, option('Hielo'), option('Sirope', 50))
    const body = bar.input({
      name: ' Café ',
      description: ' De Colombia ',
      allergens: ['nuts'],
      option_groups: [kind, extras],
    })
    // Repeating the creation changes nothing.
    for (let i = 0; i < 2; i++) {
      expect(answer(await bar.save(id, body))).toEqual([200, { id, version: 1 }])
    }
    const { section_id: _, ...fields } = body
    const available = (each: ReturnType<typeof group>) => ({
      ...each,
      name_en: null,
      options: each.options.map((o) => ({ ...o, name_en: null, is_available: true })),
    })
    expect(await bar.product(id)).toEqual({
      ...fields,
      id,
      name_en: null,
      description_en: null,
      photo_id: null,
      version: 1,
      name: 'Café',
      description: 'De Colombia',
      is_available: true,
      is_active: true,
      option_groups: [available(kind), available(extras)],
    })
    const [section] = await bar.publicMenu()
    expect(section.products).toMatchObject([
      {
        id,
        name: { es: 'Café', en: null },
        description: { es: 'De Colombia', en: null },
        price_cents: 150,
        allergens: ['nuts'],
        option_groups: [{ id: kind.id }, { id: extras.id }],
      },
    ])
    expect((await bar.order(id, 170, [milk.id])).status).toBe(201)
  })

  it('keep what is sold out when they are edited, and the English of what is the same', async () => {
    const bar = await openBar()
    const [espresso, cut, late] = [option('Solo'), option('Cortado'), option('Bombón')]
    const kind = group('Tipo', 1, 1, espresso, cut)
    const id = await bar.add({
      description: 'Caliente',
      option_groups: [kind, group('Vaso', 0, 1, option('Grande'))],
    })
    await query(`update orders.products set name_en = 'Coffee', description_en = 'Hot' where id = $1`, [id])
    await query(`update orders.option_groups set name_en = 'Type' where id = $1`, [kind.id])
    await query(`update orders.options set name_en = 'Espresso' where id = $1`, [espresso.id])
    await bar.manage('PUT', `/products/${id}/availability`, { is_available: false })
    await bar.manage('PUT', `/options/${espresso.id}/availability`, { is_available: false })

    const res = await bar.save(
      id,
      bar.input({
        version: 1,
        description: 'Caliente',
        price_cents: 200,
        // In another order, with one gone, another new and without the second group.
        option_groups: [{ ...kind, options: [late, { ...espresso, name: 'Corto' }] }],
      }),
    )
    expect(answer(res)).toEqual([200, { id, version: 2 }])
    expect(await bar.product(id)).toMatchObject({ is_available: false, price_cents: 200 })
    const [shown] = (await bar.publicMenu())[0].products
    expect(shown).toMatchObject({
      name: { es: 'Café', en: 'Coffee' },
      description: { es: 'Caliente', en: 'Hot' },
      is_available: false,
    })
    expect(shown.option_groups).toEqual([
      {
        id: kind.id,
        name: { es: 'Tipo', en: 'Type' },
        min_choices: 1,
        max_choices: 1,
        options: [
          { ...late, name: { es: 'Bombón', en: null }, is_available: true },
          { ...espresso, name: { es: 'Corto', en: null }, is_available: false },
        ],
      },
    ])
  })

  it('refuse to overwrite the changes of another manager', async () => {
    const bar = await openBar()
    const other = await bar.hire('manager')
    const id = await bar.add()
    const [first, second] = await race(
      { table: 'merchants', id: bar.id },
      () => bar.save(id, bar.input({ version: 1, name: 'Primero' })),
      () => other.call('PUT', `/manager/products/${id}`, bar.input({ version: 1, name: 'Segundo' })),
    )
    expect([first.body.version, answer(second)]).toEqual([2, refusal(409, 'product_changed')])
    expect(await bar.product(id)).toMatchObject({ name: 'Primero', version: 2 })
  })

  it('change nothing if any id belongs to something else', async () => {
    const bar = await openBar()
    const kind = group('Tipo', 0, 1, option('Solo'))
    const id = await bar.add({ option_groups: [kind] })
    const other = await bar.add({ name: 'Té' })
    const before = await bar.sections()
    const moved = { ...group('Otro', 0, 1), options: kind.options }
    for (const [target, option_groups] of [
      [other, [kind]],
      [other, [moved]],
      // An option cannot go from one group to another either.
      [id, [{ ...kind, options: [option('X')] }, moved]],
    ] as const) {
      const res = await bar.save(target, bar.input({ version: 1, name: 'Mal', option_groups }))
      expect([answer(res), await bar.sections()]).toEqual([CONFLICT, before])
    }
  })

  it('go to the end of another section, and are retired and restored', async () => {
    const bar = await openBar()
    const [coffee, tea] = [await bar.add(), await bar.add({ name: 'Té' })]
    await bar.add({ section_id: bar.food, name: 'Tapa' })
    const order = async () => (await bar.sections()).map((section) => names(section.products))
    expect(await order()).toEqual([['Café', 'Té'], ['Tapa']])
    await bar.save(coffee, bar.input({ version: 1, section_id: bar.food }))
    expect(await order()).toEqual([['Té'], ['Tapa', 'Café']])
    await bar.save(coffee, bar.input({ version: 2 }))
    expect(await order()).toEqual([['Té', 'Café'], ['Tapa']])

    for (let i = 0; i < 2; i++) {
      expect(answer(await bar.manage('POST', `/products/${tea}/retire`))).toEqual([200, { id: tea }])
    }
    expect((await bar.product(tea)).is_active).toBe(false)
    expect(names((await bar.publicMenu())[0].products)).toEqual(['Café'])
    for (let i = 0; i < 2; i++) {
      expect(answer(await bar.manage('POST', `/products/${tea}/restore`))).toEqual([200, { id: tea }])
    }
    expect(names((await bar.publicMenu())[0].products)).toEqual(['Café', 'Té'])
  })

  it('are sorted only with the exact list of the active ones of the section', async () => {
    const bar = await openBar()
    const [coffee, tea] = [await bar.add(), await bar.add({ name: 'Té' })]
    const tapa = await bar.add({ section_id: bar.food, name: 'Tapa' })
    const sort = (section: string, ...ids: string[]) =>
      bar.manage('PUT', `/sections/${section}/products/order`, { ids })
    for (const ids of [[], [tea], [tea, coffee, tapa], [tea, tapa]]) {
      expect(answer(await sort(bar.drinks, ...ids))).toEqual(CHANGED)
    }
    expect((await sort(bar.drinks, tea, tea)).status).toBe(400)
    expect(answer(await sort(bar.drinks, tea, coffee))).toEqual([204, undefined])
    expect(names((await bar.publicMenu())[0].products)).toEqual(['Té', 'Café'])
    await bar.manage('POST', `/products/${tapa}/retire`)
    expect((await sort(bar.food)).status).toBe(204)
  })

  it('can be 500, counting the retired ones', async () => {
    const bar = await openBar()
    const id = await bar.add()
    await query(
      `insert into orders.products (merchant_id, menu_section_id, category, station, name_es,
         price_cents, allergens, is_active)
       select $1, $2, 'other', 'bar', 'X', 1, '{}', false from generate_series(1, 499)`,
      [bar.id, bar.drinks],
    )
    expect(answer(await bar.save(randomUUID(), bar.input()))).toEqual(
      refusal(409, 'too_many_products'),
    )
    expect((await bar.save(id, bar.input({ version: 1 }))).status).toBe(200)
  })

  it('accept the largest product allowed', async () => {
    const bar = await openBar()
    const all = ['gluten', 'crustaceans', 'eggs', 'fish', 'peanuts', 'soybeans', 'milk']
    const allergens = [...all, 'nuts', 'celery', 'mustard', 'sesame', 'sulphites', 'lupin', 'molluscs']
    const options = () => Array.from({ length: 30 }, () => option('🍺'.repeat(80), 100_000, allergens))
    const option_groups = Array.from({ length: 10 }, () => group('🍺'.repeat(80), 30, 30, ...options()))
    const body = bar.input({ description: '🍺'.repeat(500), price_cents: 100_000, option_groups })
    // More than the other requests admit.
    expect(Buffer.byteLength(JSON.stringify(body))).toBeGreaterThan(64 * 1024)
    const id = randomUUID()
    expect(answer(await bar.save(id, body))).toEqual([200, { id, version: 1 }])
    expect((await bar.product(id)).option_groups).toHaveLength(10)
  })

  it.each<[string, object]>([
    ['no version', { version: undefined }],
    ['version 0', { version: 0 }],
    ['no section', { section_id: undefined }],
    ['no description', { description: undefined }],
    ['long description', { description: 'a'.repeat(501) }],
    ['empty name', { name: ' ' }],
    ['long name', { name: 'a'.repeat(81) }],
    ['unknown category', { category: 'dessert' }],
    ['unknown station', { station: 'terrace' }],
    ['negative price', { price_cents: -1 }],
    ['price too high', { price_cents: 100_001 }],
    ['decimal price', { price_cents: 1.5 }],
    ['undeclared allergens', { allergens: undefined }],
    ['unknown allergen', { allergens: ['cats'] }],
    ['repeated allergen', { allergens: ['milk', 'milk'] }],
    ['unknown field', { is_available: false }],
    ['11 groups', { option_groups: Array.from({ length: 11 }, () => group('G', 0, 1, option('O'))) }],
    ['31 options', { option_groups: [group('G', 0, 1, ...Array.from({ length: 31 }, () => option('O')))] }],
    ['a group without options', { option_groups: [group('G', 0, 1)] }],
    ['min above max', { option_groups: [group('G', 2, 1, option('A'), option('B'))] }],
    ['max 0', { option_groups: [group('G', 0, 0, option('A'))] }],
    ['max above the options', { option_groups: [group('G', 0, 2, option('A'))] }],
    ['option without allergens', { option_groups: [group('G', 0, 1, { ...option('A'), allergens: undefined as any })] }],
    ['option that costs too much', { option_groups: [group('G', 0, 1, option('A', 100_001))] }],
    ['option with a negative price', { option_groups: [group('G', 0, 1, option('A', -1))] }],
    ['option sold out', { option_groups: [group('G', 0, 1, { ...option('A'), is_available: false } as any)] }],
  ])('are refused with %s', async (_name, change) => {
    const bar = await openBar()
    expect(answer(await bar.save(randomUUID(), bar.input(change)))).toEqual(INVALID)
  })

  it('are refused with repeated ids', async () => {
    const bar = await openBar()
    const one = option('A')
    const kind = group('G', 0, 1, one)
    for (const option_groups of [
      [kind, { ...group('H', 0, 1, option('B')), id: kind.id.toUpperCase() }],
      [group('G', 0, 1, one, one)],
      [kind, group('H', 0, 1, one)],
    ]) {
      expect(answer(await bar.save(randomUUID(), bar.input({ option_groups })))).toEqual(INVALID)
    }
  })
})

describe('selling out', () => {
  it('stops orders of the product or option at once', async () => {
    const bar = await openBar()
    const [espresso, milk] = [option('Solo'), option('Con leche')]
    const id = await bar.add({ option_groups: [group('Tipo', 1, 1, espresso, milk)] })
    const setOption = (is_available: boolean) =>
      bar.manage('PUT', `/options/${milk.id}/availability`, { is_available })
    const setProduct = (is_available: boolean) =>
      bar.manage('PUT', `/products/${id}/availability`, { is_available })
    for (let i = 0; i < 2; i++) expect(answer(await setOption(false))).toEqual([204, undefined])
    expect((await bar.order(id, 150, [milk.id])).body.changes[0].reason).toBe('options_changed')
    expect((await bar.order(id, 150, [espresso.id])).status).toBe(201)
    for (let i = 0; i < 2; i++) expect(answer(await setProduct(false))).toEqual([204, undefined])
    expect((await bar.order(id, 150, [espresso.id])).body.changes[0].reason).toBe('unavailable')
    await setProduct(true)
    await setOption(true)
    expect((await bar.order(id, 150, [milk.id])).status).toBe(201)
    // It does not count as an edit.
    expect((await bar.product(id)).version).toBe(1)
    for (const body of [undefined, {}, { is_available: 'no' }, { is_available: true, x: 1 }]) {
      expect(answer(await bar.manage('PUT', `/products/${id}/availability`, body))).toEqual(INVALID)
    }
  })
})

describe('selling out while somebody saves the product', () => {
  it.each([true, false])('is kept, or refused if the option has gone (kept: %s)', async (kept) => {
    const bar = await openBar()
    const [espresso, milk] = [option('Solo'), option('Con leche')]
    const kind = group('Tipo', 1, 1, espresso, milk)
    const id = await bar.add({ option_groups: [kind] })
    const option_groups = kept ? [kind] : [{ ...kind, options: [espresso] }]
    const [saved, soldOut] = await race(
      { table: 'options', id: milk.id },
      () => bar.save(id, bar.input({ version: 1, option_groups })),
      () => bar.manage('PUT', `/options/${milk.id}/availability`, { is_available: false }),
    )
    expect(saved.status).toBe(200)
    expect(answer(soldOut)).toEqual(kept ? [204, undefined] : refusal(404, 'option_not_found'))
    const { options } = (await bar.product(id)).option_groups[0]
    expect(options.map((each: any) => each.is_available)).toEqual(kept ? [true, false] : [true])
  })
})

describe('a customer who orders while the menu changes', () => {
  /** Holds a save open between its two halves, as if the request were slow. */
  const editing = async (id: string, work: () => Promise<void>) => {
    const manager = await connect()
    try {
      await manager.query('begin')
      await manager.query('update orders.products set price_cents = 999, version = 2 where id = $1', [id])
      await manager.query('delete from orders.option_groups where product_id = $1', [id])
      await work()
      await manager.query('commit')
    } finally {
      await manager.end()
    }
  }

  it('gets the whole old menu or the whole new one, without waiting', async () => {
    const bar = await openBar()
    const espresso = option('Solo', 10)
    const id = await bar.add({ option_groups: [group('Tipo', 1, 1, espresso)] })
    await editing(id, async () => {
      const res = await bar.order(id, 160, [espresso.id])
      expect(res.status).toBe(201)
      expect(res.body.view.items[0]).toMatchObject({ unit_price_cents: 160, options: [{ name: 'Solo' }] })
    })
    expect(answer(await bar.order(id, 160, [espresso.id]))).toEqual([
      409,
      {
        error: 'menu_changed',
        changes: [{ product_id: id, reason: 'options_changed' }],
        current_total_cents: null,
      },
    ])
    expect((await bar.order(id, 999)).status).toBe(201)
  })

  it('keeps the data of what was ordered when it is changed or removed', async () => {
    const bar = await openBar()
    const espresso = option('Solo', 10)
    const id = await bar.add({ option_groups: [group('Tipo', 1, 1, espresso)] })
    await bar.order(id, 160, [espresso.id])
    await bar.save(id, bar.input({ version: 1, name: 'Té', price_cents: 500 }))
    await bar.manage('POST', `/products/${id}/retire`)
    const { sessions } = (await bar.manage('GET', '/orders/active')).body
    expect(sessions[0].items).toMatchObject([
      { id: UUID, name: 'Café', unit_price_cents: 160, options: [{ group_name: 'Tipo', name: 'Solo' }] },
    ])
  })
})
