import { sql } from 'drizzle-orm'

/**
 * SQL condition: this is the first order of a phone that joined once the table was already
 * confirmed, so nobody has checked that its owner is really there. Never true before the
 * confirmation.
 *
 * It needs a query with these aliases: `s` table_sessions, `o` orders, and `g` session_guests,
 * the phone that sent the order.
 */
export const isFirstOrderOfNewPhone = sql`(
  coalesce(g.created_at > s.opened_at, false) and not exists (
    select 1 from orders.orders p
    where p.table_session_id = o.table_session_id and p.merchant_id = o.merchant_id
      and p.session_guest_id = o.session_guest_id
      and (p.created_at, p.id) < (o.created_at, o.id))
)`
