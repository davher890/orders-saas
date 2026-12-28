import { sql } from 'drizzle-orm'
import type { Staff } from '../auth/access'
import { queryRows, type Db } from '../db/client'

const TOP_PRODUCTS = 5

type StatsRow = {
  day: string
  is_today: boolean
  tables: number
  rejected: number
  sales_cents: string
  units: string
  cancelled_units: string
  confirm_seconds: number | null
  kitchen_seconds: number | null
  bar_seconds: number | null
  hours: { hour: number; sales_cents: number }[]
  products: { name: string; quantity: number; sales_cents: number }[]
  week_ago: { tables: number; sales_cents: number }
  now: { tables: number; unconfirmed: number; sales_cents: number; on_shift: number; late_tasks: number }
}

/**
 * How a day is going at one merchant. A table belongs to the day in Spain on which it was closed,
 * as in the history, so that both add up to the same. Rejected tables only count as such.
 */
export async function readStats(db: Db, staff: Staff, day: string | null) {
  const merchantId = staff.merchantId
  const [row] = await queryRows<StatsRow>(
    db,
    sql`
      with clock as (
        select now() at time zone 'Europe/Madrid' as local
      ), asked as (
        select coalesce(${day}::date, local::date) as day, local::date as today, local from clock
      ), closed as (
        select s.*, s.opened_at is null as is_rejected
        from orders.table_sessions s, asked
        where s.merchant_id = ${merchantId} and s.status = 'closed'
          and s.closed_at >= asked.day::timestamp at time zone 'Europe/Madrid'
          and s.closed_at < (asked.day + 1)::timestamp at time zone 'Europe/Madrid'
      ), items as (
        select i.*, o.created_at as ordered_at, s.opened_at, t.finished_at as served_at
        from closed s
        join orders.orders o on o.table_session_id = s.id and o.merchant_id = s.merchant_id
        join orders.order_items i on i.order_id = o.id and i.merchant_id = o.merchant_id
        left join orders.service_tasks t
          on t.id = i.delivery_task_id and t.merchant_id = i.merchant_id and i.status = 'served'
        where not s.is_rejected
      ), sold as (
        select *, unit_price_cents::bigint * quantity as cents,
          -- What is ordered before the table is confirmed starts to be prepared then.
          extract(epoch from served_at - greatest(ordered_at, opened_at)) as seconds
        from items where status <> 'cancelled'
      )
      select asked.day::text as day, asked.day = asked.today as is_today,
        (select count(*) from closed where not is_rejected)::int as tables,
        (select count(*) from closed where is_rejected)::int as rejected,
        (select coalesce(sum(cents), 0) from sold) as sales_cents,
        (select coalesce(sum(quantity), 0) from sold) as units,
        (select coalesce(sum(quantity), 0) from items where status = 'cancelled') as cancelled_units,
        (select round(avg(extract(epoch from opened_at - created_at)))::int
          from closed where not is_rejected) as confirm_seconds,
        (select round(avg(seconds))::int from sold where station = 'kitchen') as kitchen_seconds,
        (select round(avg(seconds))::int from sold where station = 'bar') as bar_seconds,
        (select coalesce(jsonb_agg(h order by h.hour), '[]') from (
          select extract(hour from ordered_at at time zone 'Europe/Madrid')::int as hour,
            sum(cents) as sales_cents
          from sold group by 1) h) as hours,
        (select coalesce(jsonb_agg(p order by p.quantity desc, p.sales_cents desc, p.name), '[]')
          from (
            -- By product, with its current name: the name copied to the item may have changed.
            select pr.name_es as name, sum(sold.quantity) as quantity, sum(sold.cents) as sales_cents
            from sold join orders.products pr
              on pr.id = sold.product_id and pr.merchant_id = sold.merchant_id
            group by pr.id, pr.name_es
            order by 2 desc, 3 desc, 1 limit ${TOP_PRODUCTS}) p) as products,
        -- For today, only until this time: a day that is not over would always look worse.
        (select jsonb_build_object('tables', count(distinct s.id), 'sales_cents',
            coalesce(sum(i.unit_price_cents::bigint * i.quantity)
              filter (where i.status <> 'cancelled'), 0))
          from orders.table_sessions s
          left join orders.orders o on o.table_session_id = s.id and o.merchant_id = s.merchant_id
          left join orders.order_items i on i.order_id = o.id and i.merchant_id = o.merchant_id
          where s.merchant_id = ${merchantId} and s.status = 'closed' and s.opened_at is not null
            and s.closed_at >= (asked.day - 7)::timestamp at time zone 'Europe/Madrid'
            and s.closed_at < (case when asked.day = asked.today then asked.local - interval '7 days'
              else (asked.day - 6)::timestamp end) at time zone 'Europe/Madrid') as week_ago,
        jsonb_build_object(
          'tables', (select count(*) from orders.table_sessions
            where merchant_id = ${merchantId} and status in ('open', 'bill_requested')),
          'unconfirmed', (select count(*) from orders.table_sessions
            where merchant_id = ${merchantId} and status = 'pending'),
          'sales_cents', (select coalesce(sum(i.unit_price_cents::bigint * i.quantity), 0)
            from orders.table_sessions s
            join orders.orders o on o.table_session_id = s.id and o.merchant_id = s.merchant_id
            join orders.order_items i on i.order_id = o.id and i.merchant_id = o.merchant_id
            where s.merchant_id = ${merchantId} and s.status in ('open', 'bill_requested')
              and i.status <> 'cancelled'),
          'on_shift', (select count(*) from orders.staff_members
            where merchant_id = ${merchantId} and is_active and on_shift_since is not null),
          -- The same limits as in the list of alerts of the app.
          'late_tasks', (select count(*) from orders.service_tasks
            where merchant_id = ${merchantId} and status in ('open', 'claimed')
              and created_at < now() - case kind
                when 'confirm_session' then interval '2 minutes' else interval '3 minutes' end)
        ) as now
      from asked`,
  )
  const stats = row!
  return {
    server_time: staff.now,
    merchant_name: staff.merchantName,
    currency: staff.currency,
    day: stats.day,
    tables: stats.tables,
    rejected_tables: stats.rejected,
    // Postgres returns a sum as text.
    sales_cents: Number(stats.sales_cents),
    units: Number(stats.units),
    cancelled_units: Number(stats.cancelled_units),
    confirm_seconds: stats.confirm_seconds,
    kitchen_seconds: stats.kitchen_seconds,
    bar_seconds: stats.bar_seconds,
    hours: stats.hours,
    top_products: stats.products,
    week_ago: stats.week_ago,
    // On another day, how things are now says nothing.
    now: stats.is_today ? stats.now : null,
  }
}
