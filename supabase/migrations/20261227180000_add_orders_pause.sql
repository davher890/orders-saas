-- The staff can stop the orders from the customers' phones for a while when they cannot keep up.
-- Orders start again by themselves at this time, so that nobody has to remember. Null, or a time
-- in the past, means that they are not paused.
alter table orders.merchants add column orders_paused_until timestamptz;
