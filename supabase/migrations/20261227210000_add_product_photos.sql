-- Photos of the products. One each, made small by the browser of whoever uploads it.

-- Apart from orders.products, so that reading the menu never reads the images.
create table orders.product_photos (
  -- Part of its public address, which is cached for a year: another photo is another row.
  id           uuid primary key,
  merchant_id  uuid not null,
  product_id   uuid not null unique,
  -- A JPEG.
  image        bytea not null check (octet_length(image) between 1 and 153600),
  created_at   timestamptz not null default now(),
  foreign key (product_id, merchant_id) references orders.products (id, merchant_id)
);

-- It is already compressed: trying again would only waste time.
alter table orders.product_photos alter column image set storage external;

-- No policies, as in the other tables.
alter table orders.product_photos enable row level security;
