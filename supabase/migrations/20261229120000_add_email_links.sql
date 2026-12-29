-- The unsubscribe links of the commercial emails sent to bars. The emails are not sent from here:
-- whoever prepares them asks the API for one link per address before each mailing. It does not
-- belong to a merchant, because these addresses have no account.

create table orders.email_links (
  -- SHA-256 in hex of the code in the link, which is not kept.
  token_hash       text primary key check (token_hash ~ '^[0-9a-f]{64}$'),
  -- Several rows can have the same address, one per mailing, and every link keeps working.
  email            text not null check (email = lower(btrim(email)) and length(email) between 3 and 320),
  created_at       timestamptz not null default now(),
  -- Set once and never removed. One row with it is enough: that address gets no more links.
  unsubscribed_at  timestamptz
);

create index email_links_unsubscribed_idx
  on orders.email_links (email) where unsubscribed_at is not null;

alter table orders.email_links enable row level security;
