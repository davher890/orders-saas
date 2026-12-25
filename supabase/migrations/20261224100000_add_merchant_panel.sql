-- Merchant panel: accounts, several merchants per person, invitations and menu editing.

-- Someone who has given us a name. Sign-in lives in auth.users, which another application
-- shares, so an auth user without a row here is normal: it has not used this one yet.
create table orders.accounts (
  -- Deleting the auth user must always be possible: see the foreign keys that point here.
  user_id       uuid primary key references auth.users (id) on delete cascade,
  -- The name colleagues see. It may repeat; people sign in with their email.
  display_name  text not null check (btrim(display_name) <> ''),
  created_at    timestamptz not null default now(),
  -- Target of the foreign key in orders.staff_members.
  unique (user_id, display_name)
);

insert into orders.accounts (user_id, display_name)
select distinct on (user_id) user_id, display_name
from orders.staff_members order by user_id, created_at, id;

-- Somebody at two merchants could have two names until now.
update orders.staff_members sm set display_name = a.display_name
from orders.accounts a where a.user_id = sm.user_id and a.display_name <> sm.display_name;

-- Null once the account has been deleted. The row stays, because tasks point to it.
alter table orders.staff_members
  alter column user_id drop not null,
  alter column display_name drop not null,
  drop constraint staff_members_user_id_fkey,
  -- display_name is a copy that this key keeps equal to the account's: renaming the account
  -- renames its members, and deleting it erases the name here too.
  add constraint staff_members_account_fkey
    foreign key (user_id, display_name) references orders.accounts (user_id, display_name)
    match full on update cascade on delete set null,
  add constraint staff_members_active_check check (user_id is not null or not is_active);

-- Without this, deleting the account of someone active would fail, and someone on shift would
-- keep the merchant accepting orders.
create function orders.deactivate_deleted_staff() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.is_active := false;
  new.on_shift_since := null;
  return new;
end
$$;

create trigger staff_members_deactivate_deleted
  before update of user_id on orders.staff_members
  for each row when (new.user_id is null)
  execute function orders.deactivate_deleted_staff();

-- Who created the merchant. It tells a repeated request from an id that somebody else is using.
alter table orders.merchants
  add column created_by uuid references orders.accounts (user_id) on delete set null;

create index merchants_created_by_idx on orders.merchants (created_by);

-- A link that lets one person join the staff. It is valid while it has not been used or
-- revoked, has not expired, and whoever created it is still an active manager.
create table orders.staff_invitations (
  id           uuid primary key default gen_random_uuid(),
  merchant_id  uuid not null references orders.merchants (id),
  role         text not null check (role in ('manager', 'waiter', 'station')),
  -- SHA-256 of the random token in the link, which is shown once and never stored.
  token_hash   text not null unique,
  created_by   uuid not null,
  created_at   timestamptz not null default now(),
  expires_at   timestamptz not null,
  revoked_at   timestamptz,
  accepted_by  uuid,
  accepted_at  timestamptz,
  foreign key (created_by, merchant_id)
    references orders.staff_members (id, merchant_id),
  foreign key (accepted_by, merchant_id)
    references orders.staff_members (id, merchant_id),
  check (expires_at > created_at),
  check ((accepted_by is null) = (accepted_at is null)),
  check (accepted_at is null or revoked_at is null)
);

create index staff_invitations_merchant_idx
  on orders.staff_invitations (merchant_id, created_at desc);

-- A retired table keeps its label, for the history, but another table can take it.
alter table orders.dining_tables drop constraint dining_tables_merchant_id_label_key;
create unique index dining_tables_active_label_idx
  on orders.dining_tables (merchant_id, label) where is_active;
-- The dropped constraint also served the lists that include retired tables.
create index dining_tables_merchant_idx on orders.dining_tables (merchant_id);

-- Raised each time a product is saved with its options, so that a manager cannot overwrite
-- the changes of another without having seen them.
alter table orders.products add column version integer not null default 1;

-- Who closed or rejected the session. Null if it is not closed, or was closed before this column.
alter table orders.table_sessions
  add column closed_by uuid,
  add constraint table_sessions_closed_by_fkey
    foreign key (closed_by, merchant_id) references orders.staff_members (id, merchant_id),
  add constraint table_sessions_closed_by_check check (closed_by is null or status = 'closed');

-- History of closed sessions, newest first.
create index table_sessions_closed_idx
  on orders.table_sessions (merchant_id, closed_at desc, id desc) where status = 'closed';

-- No policies, as in the other tables.
alter table orders.accounts enable row level security;
alter table orders.staff_invitations enable row level security;
