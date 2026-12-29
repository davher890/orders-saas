-- The language in which the alerts of this phone are written: the one its user chose in the app.
-- Phones already registered, and apps that do not send it, keep getting them in Spanish.
alter table orders.staff_devices add column language text not null default 'es'
  check (language in ('es', 'en'));
