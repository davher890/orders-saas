create schema orders;

-- A business using the platform. Every other table is scoped to one merchant.
create table orders.merchants (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (btrim(name) <> ''),
  created_at  timestamptz not null default now()
);

-- A person (or a kitchen/bar tablet) that signs in to work for a merchant.
create table orders.staff_members (
  id              uuid primary key default gen_random_uuid(),
  merchant_id     uuid not null references orders.merchants (id),
  user_id         uuid not null references auth.users (id),
  display_name    text not null check (btrim(display_name) <> ''),
  role            text not null check (role in ('manager', 'waiter', 'station')),
  is_active       boolean not null default true,
  -- Null when off shift. Only staff on shift receive alerts.
  on_shift_since  timestamptz,
  created_at      timestamptz not null default now(),
  unique (merchant_id, user_id),
  unique (id, merchant_id)
);

create index staff_members_user_idx on orders.staff_members (user_id);

-- Phones that receive push alerts.
create table orders.staff_devices (
  id               uuid primary key default gen_random_uuid(),
  merchant_id      uuid not null,
  staff_member_id  uuid not null,
  push_token       text not null unique,
  last_seen_at     timestamptz not null default now(),
  created_at       timestamptz not null default now(),
  foreign key (staff_member_id, merchant_id)
    references orders.staff_members (id, merchant_id) on delete cascade
);

create index staff_devices_staff_idx on orders.staff_devices (staff_member_id);

-- A physical table. Named dining_tables because TABLE is a reserved word.
create table orders.dining_tables (
  id           uuid primary key default gen_random_uuid(),
  merchant_id  uuid not null references orders.merchants (id),
  label        text not null check (btrim(label) <> ''),
  -- Value encoded in the QR. Separate from id so a leaked QR can be replaced.
  qr_token     uuid not null unique default gen_random_uuid(),
  is_active    boolean not null default true,
  created_at   timestamptz not null default now(),
  unique (merchant_id, label),
  -- Target of the composite foreign key in orders.table_sessions.
  unique (id, merchant_id)
);

-- Menu. Spanish is required; the client falls back to it when English is missing.
create table orders.menu_sections (
  id           uuid primary key default gen_random_uuid(),
  merchant_id  uuid not null references orders.merchants (id),
  name_es      text not null check (btrim(name_es) <> ''),
  name_en      text,
  position     integer not null default 0,
  is_active    boolean not null default true,
  created_at   timestamptz not null default now(),
  unique (id, merchant_id)
);

create index menu_sections_merchant_idx on orders.menu_sections (merchant_id, position);

-- Products are deactivated, never deleted, once they have been ordered.
create table orders.products (
  id               uuid primary key default gen_random_uuid(),
  merchant_id      uuid not null,
  menu_section_id  uuid not null,
  category         text not null check (category in ('food', 'drink', 'other')),
  -- Where it is prepared.
  station          text not null check (station in ('kitchen', 'bar')),
  name_es          text not null check (btrim(name_es) <> ''),
  name_en          text,
  description_es   text,
  description_en   text,
  price_cents      integer not null check (price_cents >= 0),
  -- No default on purpose: the merchant must declare them, even if the list is empty.
  allergens        text[] not null check (allergens <@ array[
                     'gluten', 'crustaceans', 'eggs', 'fish', 'peanuts', 'soybeans', 'milk',
                     'nuts', 'celery', 'mustard', 'sesame', 'sulphites', 'lupin', 'molluscs'
                   ]::text[]),
  -- False when sold out: still listed, but it cannot be ordered.
  is_available     boolean not null default true,
  -- False when removed from the menu.
  is_active        boolean not null default true,
  position         integer not null default 0,
  created_at       timestamptz not null default now(),
  unique (id, merchant_id),
  foreign key (menu_section_id, merchant_id)
    references orders.menu_sections (id, merchant_id)
);

create index products_section_idx on orders.products (menu_section_id, position);

-- A choice on a product, such as size, cooking point or extras.
create table orders.option_groups (
  id           uuid primary key default gen_random_uuid(),
  merchant_id  uuid not null,
  product_id   uuid not null,
  name_es      text not null check (btrim(name_es) <> ''),
  name_en      text,
  min_choices  integer not null default 0 check (min_choices >= 0),
  max_choices  integer not null default 1 check (max_choices >= 1),
  position     integer not null default 0,
  unique (id, merchant_id),
  check (min_choices <= max_choices),
  foreign key (product_id, merchant_id)
    references orders.products (id, merchant_id) on delete cascade
);

create index option_groups_product_idx on orders.option_groups (product_id, position);

create table orders.options (
  id                 uuid primary key default gen_random_uuid(),
  merchant_id        uuid not null,
  option_group_id    uuid not null,
  name_es            text not null check (btrim(name_es) <> ''),
  name_en            text,
  price_delta_cents  integer not null default 0 check (price_delta_cents >= 0),
  -- Allergens this option adds to those of its product. No default, as in products.
  allergens          text[] not null check (allergens <@ array[
                       'gluten', 'crustaceans', 'eggs', 'fish', 'peanuts', 'soybeans', 'milk',
                       'nuts', 'celery', 'mustard', 'sesame', 'sulphites', 'lupin', 'molluscs'
                     ]::text[]),
  is_available       boolean not null default true,
  position           integer not null default 0,
  foreign key (option_group_id, merchant_id)
    references orders.option_groups (id, merchant_id) on delete cascade
);

create index options_group_idx on orders.options (option_group_id, position);

-- One party's stay at a table, from its first order until staff closes it.
--   pending:        first order sent, waiting for staff to confirm the party is there
--   open:           confirmed by staff
--   bill_requested: the party asked for the bill and chose how to pay
--   closed:         paid, or rejected by staff (opened_at is null if never confirmed)
create table orders.table_sessions (
  id               uuid primary key default gen_random_uuid(),
  merchant_id      uuid not null,
  dining_table_id  uuid not null,
  status           text not null default 'pending'
                   check (status in ('pending', 'open', 'bill_requested', 'closed')),
  payment_method   text check (payment_method in ('card', 'cash')),
  created_at       timestamptz not null default now(),
  opened_at        timestamptz,
  closed_at        timestamptz,
  -- Target of the composite foreign key in orders.orders.
  unique (id, merchant_id),
  -- Guarantees that the session and its table belong to the same merchant.
  foreign key (dining_table_id, merchant_id)
    references orders.dining_tables (id, merchant_id),
  check (status <> 'pending' or opened_at is null),
  check (status not in ('open', 'bill_requested') or opened_at is not null),
  check (status <> 'bill_requested' or payment_method is not null),
  check ((status = 'closed') = (closed_at is not null))
);

-- A table can have only one session that is not closed.
create unique index table_sessions_one_active_idx
  on orders.table_sessions (dining_table_id) where status <> 'closed';
create index table_sessions_table_created_idx
  on orders.table_sessions (dining_table_id, created_at desc);

-- A phone that joined a session. No personal data is stored.
create table orders.session_guests (
  id                uuid primary key default gen_random_uuid(),
  merchant_id       uuid not null,
  table_session_id  uuid not null,
  -- SHA-256 of a random token generated by the phone before its first request,
  -- so a retry is recognised even if the first response was lost.
  token_hash        text not null unique,
  -- Real time of joining, not of the start of the transaction, which may have waited for the
  -- session: comparing it with opened_at tells which phones joined after the confirmation.
  created_at        timestamptz not null default clock_timestamp(),
  -- Target of the composite foreign key in orders.orders.
  unique (id, table_session_id),
  foreign key (table_session_id, merchant_id)
    references orders.table_sessions (id, merchant_id) on delete cascade
);

create index session_guests_session_idx on orders.session_guests (table_session_id);

-- One submission from a phone. Its table is the table of its session.
-- It has no status of its own: progress is tracked on each item.
create table orders.orders (
  id                 uuid primary key default gen_random_uuid(),
  merchant_id        uuid not null,
  table_session_id   uuid not null,
  session_guest_id   uuid not null,
  -- Generated by the client once per order, so a retry cannot create a duplicate.
  client_request_id  uuid not null,
  created_at         timestamptz not null default now(),
  unique (table_session_id, client_request_id),
  -- Target of the composite foreign key in orders.order_items.
  unique (id, merchant_id),
  -- Guarantees that the order and its session belong to the same merchant.
  foreign key (table_session_id, merchant_id)
    references orders.table_sessions (id, merchant_id),
  -- Guarantees that the phone belongs to the session.
  foreign key (session_guest_id, table_session_id)
    references orders.session_guests (id, table_session_id)
);

create index orders_merchant_created_idx on orders.orders (merchant_id, created_at desc);

-- Something a waiter must do. Drives alerts, retries and escalation.
--   confirm_session: check that the party is really at the table
--   deliver:         take ready items from one station to the table
--   bill:            take the bill, and the card terminal if needed
-- Claiming is a single conditional update (where status = 'open'), so only one waiter wins.
create table orders.service_tasks (
  id                uuid primary key default gen_random_uuid(),
  merchant_id       uuid not null,
  table_session_id  uuid not null,
  kind              text not null check (kind in ('confirm_session', 'deliver', 'bill')),
  station           text check (station in ('kitchen', 'bar')),
  status            text not null default 'open'
                    check (status in ('open', 'claimed', 'done', 'cancelled')),
  claimed_by        uuid,
  claimed_at        timestamptz,
  finished_at       timestamptz,
  notify_count      integer not null default 0,
  last_notified_at  timestamptz,
  created_at        timestamptz not null default now(),
  unique (id, merchant_id),
  foreign key (table_session_id, merchant_id)
    references orders.table_sessions (id, merchant_id),
  foreign key (claimed_by, merchant_id)
    references orders.staff_members (id, merchant_id),
  check ((kind = 'deliver') = (station is not null)),
  check ((claimed_by is null) = (claimed_at is null)),
  check (status <> 'open' or claimed_by is null),
  check (status not in ('claimed', 'done') or claimed_by is not null),
  check ((status in ('done', 'cancelled')) = (finished_at is not null))
);

-- At most one live confirmation and one live bill request per session.
create unique index service_tasks_one_live_idx
  on orders.service_tasks (table_session_id, kind)
  where kind <> 'deliver' and status in ('open', 'claimed');
-- Items that become ready join the unclaimed delivery of the same station.
create unique index service_tasks_one_open_delivery_idx
  on orders.service_tasks (table_session_id, station)
  where kind = 'deliver' and status = 'open';
create index service_tasks_live_idx
  on orders.service_tasks (merchant_id, created_at) where status in ('open', 'claimed');
create index service_tasks_session_idx on orders.service_tasks (table_session_id);

-- Name and price are copied at order time: later menu changes must not alter them.
-- Each item moves on its own, so drinks can be served before the food is ready:
--   pending -> preparing -> ready -> served, or cancelled
create table orders.order_items (
  id                uuid primary key default gen_random_uuid(),
  merchant_id       uuid not null,
  order_id          uuid not null,
  product_id        uuid not null,
  -- Set when the item becomes ready.
  delivery_task_id  uuid,
  status            text not null default 'pending'
                    check (status in ('pending', 'preparing', 'ready', 'served', 'cancelled')),
  cancelled_by      text check (cancelled_by in ('guest', 'staff')),
  category          text not null check (category in ('food', 'drink', 'other')),
  station           text not null check (station in ('kitchen', 'bar')),
  name              text not null check (btrim(name) <> ''),
  -- Includes the supplements of the chosen options.
  unit_price_cents  integer not null check (unit_price_cents >= 0),
  quantity          integer not null default 1 check (quantity > 0),
  notes             text,
  -- Cart order inside its order.
  position          integer not null default 0,
  created_at        timestamptz not null default now(),
  unique (id, merchant_id),
  check (status not in ('ready', 'served') or delivery_task_id is not null),
  check ((status = 'cancelled') = (cancelled_by is not null)),
  -- Guarantees that the item and its order belong to the same merchant.
  foreign key (order_id, merchant_id)
    references orders.orders (id, merchant_id) on delete cascade,
  foreign key (product_id, merchant_id)
    references orders.products (id, merchant_id),
  foreign key (delivery_task_id, merchant_id)
    references orders.service_tasks (id, merchant_id)
);

create index order_items_order_idx on orders.order_items (order_id);
create index order_items_delivery_idx on orders.order_items (delivery_task_id);
-- Work queue for the kitchen, bar and waiter screens.
create index order_items_active_idx
  on orders.order_items (merchant_id, station, created_at)
  where status in ('pending', 'preparing', 'ready');

-- Options chosen for an item, copied at order time.
create table orders.order_item_options (
  id                 uuid primary key default gen_random_uuid(),
  merchant_id        uuid not null,
  order_item_id      uuid not null,
  group_name         text not null,
  name               text not null,
  price_delta_cents  integer not null check (price_delta_cents >= 0),
  foreign key (order_item_id, merchant_id)
    references orders.order_items (id, merchant_id) on delete cascade
);

create index order_item_options_item_idx on orders.order_item_options (order_item_id);

-- No policies yet, so client roles are denied by default.
alter table orders.merchants enable row level security;
alter table orders.staff_members enable row level security;
alter table orders.staff_devices enable row level security;
alter table orders.dining_tables enable row level security;
alter table orders.menu_sections enable row level security;
alter table orders.products enable row level security;
alter table orders.option_groups enable row level security;
alter table orders.options enable row level security;
alter table orders.table_sessions enable row level security;
alter table orders.session_guests enable row level security;
alter table orders.orders enable row level security;
alter table orders.service_tasks enable row level security;
alter table orders.order_items enable row level security;
alter table orders.order_item_options enable row level security;
