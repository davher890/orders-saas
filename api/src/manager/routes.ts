import { Hono } from 'hono'
import { addStaffRoute, type StaffRoute } from '../auth/access'
import { parseId } from '../validation'
import { translateProduct, translateSection } from './english'
import { createInvitation, readInvitations, revokeInvitation } from './invitations'
import {
  readManagedMenu,
  restoreProduct,
  restoreSection,
  retireProduct,
  retireSection,
  saveProduct,
  saveSection,
  setOptionAvailability,
  setProductAvailability,
  sortProducts,
  sortSections,
} from './menu'
import { changeCurrency, readMerchant, renameMerchant, saveReviewUrl } from './merchant'
import { readActiveOrders, readOrderHistory } from './orders'
import { deletePhoto, savePhoto } from './photos'
import { addStaff, changeStaff, readStaffList } from './staff'
import { createAccess } from './staff-access'
import { readStats } from './stats'
import {
  createTables,
  readManagedTables,
  renameTable,
  renewQr,
  restoreTable,
  retireTable,
} from './tables'
import {
  parseAvailability,
  parseCurrency,
  parseHistory,
  parseLabels,
  parseMerchantName,
  parseNewStaff,
  parsePhoto,
  parseProduct,
  parseProductEnglish,
  parseReviewUrl,
  parseProductOrder,
  parseRenewal,
  parseRole,
  parseSection,
  parseSectionEnglish,
  parseSectionOrder,
  parseStaffChange,
  parseStatsDay,
  parseTable,
} from './validation'

/** Routes of the merchant panel. The contract is docs/api-panel.md. */
export const managerRoutes = new Hono<{ Bindings: Env }>()

/** A staff route that only managers may call. */
function add<Input = undefined>(
  method: Parameters<typeof addStaffRoute>[1],
  path: string,
  route: Omit<StaffRoute<Input>, 'roles'>,
): void {
  addStaffRoute(managerRoutes, method, `/manager${path}`, { ...route, roles: ['manager'] })
}

add('GET', '/merchant', { run: ({ db, staff }) => readMerchant(db, staff) })
add('PUT', '/merchant', {
  input: parseMerchantName,
  run: ({ db, staff, input: name }) => renameMerchant(db, staff, name),
})
add('PUT', '/merchant/review-url', {
  input: parseReviewUrl,
  run: ({ db, staff, input: url }) => saveReviewUrl(db, staff, url),
})
add('PUT', '/merchant/currency', {
  input: parseCurrency,
  run: ({ db, staff, input: currency }) => changeCurrency(db, staff, currency),
})

add('GET', '/invitations', { run: ({ db, staff }) => readInvitations(db, staff) })
add('POST', '/invitations', {
  input: parseRole,
  run: ({ db, staff, input: role }) => createInvitation(db, staff, role),
})
add('DELETE', '/invitations/:id', {
  input: parseId,
  run: ({ db, staff, input: id }) => revokeInvitation(db, staff, id),
})

add('GET', '/tables', { run: ({ db, staff }) => readManagedTables(db, staff) })
add('POST', '/tables', {
  input: parseLabels,
  run: ({ db, staff, input: labels }) => createTables(db, staff, labels),
})
add('PUT', '/tables/:id', {
  input: parseTable,
  run: ({ db, staff, input }) => renameTable(db, staff, input),
})
add('POST', '/tables/:id/retire', {
  input: parseId,
  run: ({ db, staff, input: id }) => retireTable(db, staff, id),
})
add('POST', '/tables/:id/restore', {
  input: parseId,
  run: ({ db, staff, input: id }) => restoreTable(db, staff, id),
})
add('POST', '/tables/:id/renew-qr', {
  input: parseRenewal,
  run: ({ db, staff, input }) => renewQr(db, staff, input),
})

add('GET', '/menu', { run: ({ db, staff }) => readManagedMenu(db, staff) })
// Before the route of one section, which would take "order" for its id.
add('PUT', '/sections/order', {
  input: parseSectionOrder,
  run: ({ db, staff, input: ids }) => sortSections(db, staff, ids),
})
add('PUT', '/sections/:id', {
  input: parseSection,
  run: ({ db, staff, input }) => saveSection(db, staff, input),
})
add('POST', '/sections/:id/retire', {
  input: parseId,
  run: ({ db, staff, input: id }) => retireSection(db, staff, id),
})
add('POST', '/sections/:id/restore', {
  input: parseId,
  run: ({ db, staff, input: id }) => restoreSection(db, staff, id),
})
add('PUT', '/sections/:id/products/order', {
  input: parseProductOrder,
  run: ({ db, staff, input }) => sortProducts(db, staff, input),
})
add('PUT', '/products/:id', {
  largeBody: true,
  input: parseProduct,
  run: ({ db, staff, input }) => saveProduct(db, staff, input),
})
add('POST', '/products/:id/retire', {
  input: parseId,
  run: ({ db, staff, input: id }) => retireProduct(db, staff, id),
})
add('POST', '/products/:id/restore', {
  input: parseId,
  run: ({ db, staff, input: id }) => restoreProduct(db, staff, id),
})
add('PUT', '/products/:id/availability', {
  input: parseAvailability,
  run: ({ db, staff, input }) => setProductAvailability(db, staff, input),
})
add('PUT', '/sections/:id/english', {
  input: parseSectionEnglish,
  run: ({ db, staff, input }) => translateSection(db, staff, input),
})
add('PUT', '/products/:id/english', {
  largeBody: true,
  input: parseProductEnglish,
  run: ({ db, staff, input }) => translateProduct(db, staff, input),
})
add('PUT', '/products/:id/photo', {
  largeBody: true,
  input: parsePhoto,
  run: ({ db, staff, input }) => savePhoto(db, staff, input),
})
add('DELETE', '/products/:id/photo', {
  input: parseId,
  run: ({ db, staff, input: id }) => deletePhoto(db, staff, id),
})
add('PUT', '/options/:id/availability', {
  input: parseAvailability,
  run: ({ db, staff, input }) => setOptionAvailability(db, staff, input),
})

add('GET', '/staff', { run: ({ db, staff }) => readStaffList(db, staff) })
add('POST', '/staff', {
  input: parseNewStaff,
  run: ({ db, staff, input }) => addStaff(db, staff, input),
})
add('POST', '/staff/:id/access', {
  input: parseId,
  run: ({ db, staff, input: id }) => createAccess(db, staff, id),
})
add('PUT', '/staff/:id', {
  opensTasks: true,
  input: parseStaffChange,
  run: ({ db, staff, input }) => changeStaff(db, staff, input),
})

add('GET', '/orders/active', { run: ({ db, staff }) => readActiveOrders(db, staff) })
add('GET', '/orders/history', {
  input: parseHistory,
  run: ({ db, staff, input }) => readOrderHistory(db, staff, input),
})
add('GET', '/stats', {
  input: parseStatsDay,
  run: ({ db, staff, input: day }) => readStats(db, staff, day),
})
