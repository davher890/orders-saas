-- The currency of every price and total of the merchant, as an ISO 4217 code. Amounts stay in
-- integer hundredths of the unit (_cents) in every currency, even in those that do not use
-- decimals. Changing it converts nothing: the same numbers are then in the new currency.
alter table orders.merchants add column currency text not null default 'EUR'
  check (currency in ('EUR', 'USD', 'MXN', 'COP', 'CLP', 'ARS', 'PEN'));
