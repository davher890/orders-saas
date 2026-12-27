import { randomUUID } from 'node:crypto'
import { describe, expect, it } from 'vitest'
import { answer, refusal, useStaffApi } from './staff-support'
import { merchantId, optionId, productId, qr, sectionId } from './support'

const { call, query, tokenOf } = useStaffApi()

const INVALID = refusal(400, 'invalid_request')
const manage = (method: string, path: string, body?: unknown) =>
  call(method, `/v1/manager${path}`, tokenOf('manager'), body, merchantId(1))
const jpeg = (length = 100, fill = 7) =>
  Buffer.concat([Buffer.of(255, 216, 255), Buffer.alloc(length - 3, fill)])
const COFFEE = productId(15)
const TYPE = '50000000-0000-4000-8000-000000000008'
/** What a customer sees of the coffee. */
const coffee = async () =>
  (await call('GET', `/v1/t/${qr(1)}/menu`)).body.sections
    .flatMap((section: any) => section.products)
    .find((product: any) => product.id === COFFEE)
const managed = async () =>
  (await manage('GET', '/menu')).body.sections
    .flatMap((section: any) => section.products)
    .find((product: any) => product.id === COFFEE)

describe('photos', () => {
  const upload = (image: Buffer, id: string = randomUUID(), product = COFFEE) =>
    manage('PUT', `/products/${product}/photo`, { id, image: image.toString('base64') })

  it('are shown in the menu until they are replaced or deleted', async () => {
    const [first, second] = [randomUUID(), randomUUID()]
    for (let i = 0; i < 2; i++) {
      expect(answer(await upload(jpeg(), first))).toEqual([200, { photo_id: first }])
    }
    expect((await coffee()).photo_id).toBe(first)
    expect((await managed()).photo_id).toBe(first)
    const shown = await call('GET', `/v1/photos/${first}`)
    expect(shown.status).toBe(200)
    expect(shown.headers.get('Content-Type')).toBe('image/jpeg')
    expect(shown.headers.get('Cache-Control')).toBe('public, max-age=31536000, immutable')
    expect(shown.body.equals(jpeg())).toBe(true)

    await upload(jpeg(200), second)
    expect((await coffee()).photo_id).toBe(second)
    const gone = await call('GET', `/v1/photos/${first}`)
    expect(answer(gone)).toEqual(refusal(404, 'photo_not_found'))
    expect(gone.headers.get('Cache-Control')).toBe('no-store')

    for (let i = 0; i < 2; i++) {
      expect((await manage('DELETE', `/products/${COFFEE}/photo`)).status).toBe(204)
    }
    expect((await coffee()).photo_id).toBeNull()
    expect(await query('select 1 from orders.product_photos')).toEqual([])
  })

  it('must be a JPEG of up to 150 KB', async () => {
    expect((await upload(jpeg(150 * 1024))).status).toBe(200)
    for (const image of [jpeg(150 * 1024 + 1), Buffer.from('<svg/>'), Buffer.alloc(0)]) {
      expect(answer(await upload(image))).toEqual(INVALID)
    }
    const body = { id: randomUUID(), image: 'no es base64' }
    expect(answer(await manage('PUT', `/products/${COFFEE}/photo`, body))).toEqual(INVALID)
  })

  it('cannot take the id of the photo of another product', async () => {
    const id = randomUUID()
    await upload(jpeg(), id)
    expect(answer(await upload(jpeg(50), id, productId(1)))).toEqual(refusal(409, 'request_conflict'))
    expect((await coffee()).photo_id).toBe(id)
  })
})

describe('English texts', () => {
  const translate = (change: object = {}) =>
    manage('PUT', `/products/${COFFEE}/english`, {
      version: 1,
      name_en: 'Coffee cup',
      description_en: null,
      option_groups: [{ id: TYPE, name_en: 'Kind' }],
      options: [
        { id: optionId(18), name_en: 'Black' },
        { id: optionId(19), name_en: ' ' },
        // Of another product: ignored.
        { id: optionId(1), name_en: 'Mine' },
      ],
      ...change,
    })

  it('are saved together and shown to the customers', async () => {
    const before = await query('select name_en from orders.options where id = $1', [optionId(1)])
    expect(answer(await translate())).toEqual([200, { id: COFFEE }])
    const shown = await coffee()
    expect(shown.name).toEqual({ es: 'Café', en: 'Coffee cup' })
    expect(shown.option_groups[0].name.en).toBe('Kind')
    // Those not sent are left as they were, and an empty one is none.
    expect(shown.option_groups[0].options.map((o: any) => o.name.en)).toEqual([
      'Black',
      null,
      'With milk',
      'With soy drink',
    ])
    const after = await query('select name_en from orders.options where id = $1', [optionId(1)])
    expect(after).toEqual(before)
    const mine = await managed()
    expect([mine.name_en, mine.description_en, mine.option_groups[0].name_en]).toEqual([
      'Coffee cup',
      null,
      'Kind',
    ])
  })

  it('are refused if the Spanish has changed since', async () => {
    expect(answer(await translate({ version: 2 }))).toEqual(refusal(409, 'product_changed'))
    expect((await coffee()).name.en).toBe('Coffee')
    for (const change of [{ version: null }, { name_en: 'x'.repeat(81) }, { other: 1 }]) {
      expect(answer(await translate(change))).toEqual(INVALID)
    }
  })

  it('of a section last until its Spanish name changes', async () => {
    const section = sectionId(1)
    const english = async () =>
      (await manage('GET', '/menu')).body.sections.find((s: any) => s.id === section).name_en
    const res = await manage('PUT', `/sections/${section}/english`, { name_en: 'Cold drinks' })
    expect(answer(res)).toEqual([200, { id: section }])
    await manage('PUT', `/sections/${section}`, { name: 'Bebidas' })
    expect(await english()).toBe('Cold drinks')
    await manage('PUT', `/sections/${section}`, { name: 'Refrescos' })
    expect(await english()).toBeNull()
  })
})
