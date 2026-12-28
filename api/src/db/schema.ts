import { relations } from 'drizzle-orm'
import { boolean, integer, pgSchema, text, timestamp, uuid } from 'drizzle-orm/pg-core'
import { CURRENCIES } from '../currency'

// Typed view of the tables the customer API uses. The source of truth is
// supabase/migrations: never generate migrations from this file.
const ordersSchema = pgSchema('orders')

const id = () => uuid('id').primaryKey().defaultRandom()
const merchantId = () => uuid('merchant_id').notNull()
const createdAt = () => timestamp('created_at', { withTimezone: true }).notNull().defaultNow()
const position = () => integer('position').notNull().default(0)

export const merchants = ordersSchema.table('merchants', {
  id: id(),
  name: text('name').notNull(),
  googleReviewUrl: text('google_review_url'),
  currency: text('currency', { enum: CURRENCIES }).notNull(),
})

export const staffMembers = ordersSchema.table('staff_members', {
  id: id(),
  merchantId: merchantId(),
  role: text('role', { enum: ['manager', 'waiter', 'station'] }).notNull(),
  isActive: boolean('is_active').notNull(),
  onShiftSince: timestamp('on_shift_since', { withTimezone: true }),
})

export const diningTables = ordersSchema.table('dining_tables', {
  id: id(),
  merchantId: merchantId(),
  label: text('label').notNull(),
  qrToken: uuid('qr_token').notNull(),
  isActive: boolean('is_active').notNull(),
})

export const menuSections = ordersSchema.table('menu_sections', {
  id: id(),
  merchantId: merchantId(),
  nameEs: text('name_es').notNull(),
  nameEn: text('name_en'),
  position: position(),
  isActive: boolean('is_active').notNull(),
})

export const products = ordersSchema.table('products', {
  id: id(),
  merchantId: merchantId(),
  menuSectionId: uuid('menu_section_id').notNull(),
  category: text('category', { enum: ['food', 'drink', 'other'] }).notNull(),
  station: text('station', { enum: ['kitchen', 'bar'] }).notNull(),
  nameEs: text('name_es').notNull(),
  nameEn: text('name_en'),
  descriptionEs: text('description_es'),
  descriptionEn: text('description_en'),
  priceCents: integer('price_cents').notNull(),
  allergens: text('allergens').array().notNull(),
  isAvailable: boolean('is_available').notNull(),
  isActive: boolean('is_active').notNull(),
  position: position(),
})

/** Without the image, so that it is never read by accident. */
export const productPhotos = ordersSchema.table('product_photos', {
  id: uuid('id').primaryKey(),
  merchantId: merchantId(),
  productId: uuid('product_id').notNull(),
})

export const optionGroups = ordersSchema.table('option_groups', {
  id: id(),
  merchantId: merchantId(),
  productId: uuid('product_id').notNull(),
  nameEs: text('name_es').notNull(),
  nameEn: text('name_en'),
  minChoices: integer('min_choices').notNull(),
  maxChoices: integer('max_choices').notNull(),
  position: position(),
})

export const options = ordersSchema.table('options', {
  id: id(),
  merchantId: merchantId(),
  optionGroupId: uuid('option_group_id').notNull(),
  nameEs: text('name_es').notNull(),
  nameEn: text('name_en'),
  priceDeltaCents: integer('price_delta_cents').notNull(),
  allergens: text('allergens').array().notNull(),
  isAvailable: boolean('is_available').notNull(),
  position: position(),
})

export const tableSessions = ordersSchema.table('table_sessions', {
  id: id(),
  merchantId: merchantId(),
  diningTableId: uuid('dining_table_id').notNull(),
  status: text('status', { enum: ['pending', 'open', 'bill_requested', 'closed'] })
    .notNull()
    .default('pending'),
  paymentMethod: text('payment_method', { enum: ['card', 'cash'] }),
  createdAt: createdAt(),
  // Null while nobody has confirmed it, and for ever if it was rejected.
  openedAt: timestamp('opened_at', { withTimezone: true }),
})

export const sessionGuests = ordersSchema.table('session_guests', {
  id: id(),
  merchantId: merchantId(),
  tableSessionId: uuid('table_session_id').notNull(),
  tokenHash: text('token_hash').notNull(),
})

export const orders = ordersSchema.table('orders', {
  id: id(),
  merchantId: merchantId(),
  tableSessionId: uuid('table_session_id').notNull(),
  sessionGuestId: uuid('session_guest_id').notNull(),
  clientRequestId: uuid('client_request_id').notNull(),
  createdAt: createdAt(),
})

export const serviceTasks = ordersSchema.table('service_tasks', {
  id: id(),
  merchantId: merchantId(),
  tableSessionId: uuid('table_session_id').notNull(),
  kind: text('kind', { enum: ['confirm_session', 'deliver', 'bill'] }).notNull(),
})

export const orderItems = ordersSchema.table('order_items', {
  id: id(),
  merchantId: merchantId(),
  orderId: uuid('order_id').notNull(),
  productId: uuid('product_id').notNull(),
  status: text('status', { enum: ['pending', 'preparing', 'ready', 'served', 'cancelled'] })
    .notNull()
    .default('pending'),
  category: text('category', { enum: ['food', 'drink', 'other'] }).notNull(),
  station: text('station', { enum: ['kitchen', 'bar'] }).notNull(),
  name: text('name').notNull(),
  unitPriceCents: integer('unit_price_cents').notNull(),
  quantity: integer('quantity').notNull(),
  notes: text('notes'),
  position: position(),
  createdAt: createdAt(),
})

export const orderItemOptions = ordersSchema.table('order_item_options', {
  id: id(),
  merchantId: merchantId(),
  orderItemId: uuid('order_item_id').notNull(),
  groupName: text('group_name').notNull(),
  name: text('name').notNull(),
  priceDeltaCents: integer('price_delta_cents').notNull(),
})

// Every relation includes merchant_id, so nested reads cannot cross merchants.
export const menuSectionRelations = relations(menuSections, ({ many }) => ({
  products: many(products),
}))

export const productRelations = relations(products, ({ one, many }) => ({
  section: one(menuSections, {
    fields: [products.menuSectionId, products.merchantId],
    references: [menuSections.id, menuSections.merchantId],
  }),
  optionGroups: many(optionGroups),
  photo: one(productPhotos, {
    fields: [products.id, products.merchantId],
    references: [productPhotos.productId, productPhotos.merchantId],
  }),
}))

export const optionGroupRelations = relations(optionGroups, ({ one, many }) => ({
  product: one(products, {
    fields: [optionGroups.productId, optionGroups.merchantId],
    references: [products.id, products.merchantId],
  }),
  options: many(options),
}))

export const optionRelations = relations(options, ({ one }) => ({
  group: one(optionGroups, {
    fields: [options.optionGroupId, options.merchantId],
    references: [optionGroups.id, optionGroups.merchantId],
  }),
}))

export const orderRelations = relations(orders, ({ many }) => ({
  items: many(orderItems),
}))

export const orderItemRelations = relations(orderItems, ({ one, many }) => ({
  order: one(orders, {
    fields: [orderItems.orderId, orderItems.merchantId],
    references: [orders.id, orders.merchantId],
  }),
  product: one(products, {
    fields: [orderItems.productId, orderItems.merchantId],
    references: [products.id, products.merchantId],
  }),
  options: many(orderItemOptions),
}))

export const orderItemOptionRelations = relations(orderItemOptions, ({ one }) => ({
  item: one(orderItems, {
    fields: [orderItemOptions.orderItemId, orderItemOptions.merchantId],
    references: [orderItems.id, orderItems.merchantId],
  }),
}))
