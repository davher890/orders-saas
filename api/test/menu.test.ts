import { randomUUID } from 'node:crypto'
import pg from 'pg'
import { describe, expect, it, vi } from 'vitest'
import { merchantId, optionId, productId, qr, sectionId, tableId, useTestDatabase } from './support'

const { call, query } = useTestDatabase()

describe('GET /v1/t/:qr_token/menu', () => {
  it('returns the menu of the table in the order set by the merchant', async () => {
    await query('update orders.products set position = 0 where id = $1', [productId(4)])
    const { status, headers, body } = await call('GET', `/v1/t/${qr(1)}/menu`)

    expect(status).toBe(200)
    expect(headers.get('Cache-Control')).toBe('public, max-age=30')
    expect(body.merchant).toEqual({ name: 'Bar La Gaviota Inventada', currency: 'EUR' })
    expect(body.table).toEqual({ label: 'Terraza 1' })
    expect(body.accepting_orders).toBe(true)
    expect(body.sections.map((s: any) => s.name.es)).toEqual([
      'Bebidas',
      'Raciones',
      'Bocadillos y hamburguesas',
      'Postres y cafés',
    ])
    expect(body.sections[0].products.map((p: any) => p.id)).toEqual([4, 1, 2, 3].map(productId))
    expect(body.sections[3].products[2]).toEqual({
      id: productId(15),
      name: { es: 'Café', en: 'Coffee' },
      description: { es: null, en: null },
      category: 'drink',
      price_cents: 150,
      allergens: [],
      is_available: true,
      photo_id: null,
      option_groups: [
        {
          id: '50000000-0000-4000-8000-000000000008',
          name: { es: 'Tipo', en: 'Type' },
          min_choices: 1,
          max_choices: 1,
          options: [
            ['Solo', 'Espresso', 0, []],
            ['Cortado', 'With a dash of milk', 0, ['milk']],
            ['Con leche', 'With milk', 0, ['milk']],
            ['Con bebida de soja', 'With soy drink', 20, ['soybeans']],
          ].map(([es, en, price_delta_cents, allergens], i) => ({
            id: optionId(18 + i),
            name: { es, en },
            price_delta_cents,
            allergens,
            is_available: true,
          })),
        },
      ],
    })
  })

  it('lists sold-out products but not inactive ones or empty sections', async () => {
    await query('update orders.products set is_active = false where id = $1', [productId(1)])
    await query('update orders.menu_sections set is_active = false where id = $1', [sectionId(4)])
    await query('update orders.products set is_active = false where menu_section_id = $1', [
      sectionId(3),
    ])
    const { body } = await call('GET', `/v1/t/${qr(1)}/menu`)

    expect(body.sections.map((s: any) => s.id)).toEqual([sectionId(1), sectionId(2)])
    const products = body.sections.flatMap((s: any) => s.products)
    expect(products.find((p: any) => p.id === productId(8)).is_available).toBe(false)
    expect(products.some((p: any) => p.id === productId(1))).toBe(false)
  })

  it('shows each merchant only its own menu, and whether anyone is on shift', async () => {
    const { body } = await call('GET', `/v1/t/${qr(4)}/menu`)
    expect(body.merchant.name).toBe('Cafetería Luna Ficticia')
    expect(body.accepting_orders).toBe(false)
    expect(body.sections.flatMap((s: any) => s.products).map((p: any) => p.id)).toEqual([
      productId(16),
    ])
  })

  it('does not count stations or inactive staff as able to take orders', async () => {
    for (const change of ["role = 'station'", 'is_active = false', 'on_shift_since = null']) {
      await query(
        `update orders.staff_members set role = 'waiter', is_active = true, on_shift_since = now()`,
      )
      await query(`update orders.staff_members set ${change} where merchant_id = $1`, [
        merchantId(1),
      ])
      const { body } = await call('GET', `/v1/t/${qr(1)}/menu`)
      expect(body.accepting_orders, change).toBe(false)
    }
  })

  it('returns 404 for an unknown code or an inactive table', async () => {
    await query('update orders.dining_tables set is_active = false where id = $1', [tableId(2)])
    for (const code of [randomUUID(), qr(2)]) {
      const res = await call('GET', `/v1/t/${code}/menu`)
      expect(res.status).toBe(404)
      expect(res.body).toEqual({ error: 'table_not_found' })
      expect(res.headers.get('Cache-Control')).toBe('no-store')
    }
  })

  it('does not log an error when it closes its own connection', async () => {
    const log = vi.spyOn(console, 'error').mockImplementation(() => {})
    // What pg does in Workers: the read in progress fails when the socket is closed.
    const end = vi.spyOn(pg.Client.prototype, 'end').mockImplementationOnce(async function (
      this: pg.Client,
    ) {
      this.emit('error', new TypeError('This socket has been closed.'))
      await this.end()
    })
    try {
      expect((await call('GET', `/v1/t/${qr(1)}/menu`)).status).toBe(200)
      expect(end).toHaveBeenCalled()
      expect(log).not.toHaveBeenCalled()
    } finally {
      end.mockRestore()
      log.mockRestore()
    }
  })
})
