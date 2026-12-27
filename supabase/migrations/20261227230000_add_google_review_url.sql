-- Where the customers can review the venue on Google. It is offered once their table is closed.
-- Null if the venue does not want it.
alter table orders.merchants add column google_review_url text
  check (google_review_url like 'https://%' and length(google_review_url) <= 500);
