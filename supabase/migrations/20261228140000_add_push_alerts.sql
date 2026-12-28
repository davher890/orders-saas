-- Alerts that reach the staff with the phone locked, by Web Push, and their repeats.

-- Nothing has ever written here. A row would have a token of another push system, which cannot
-- be turned into a Web Push subscription: that phone would have to turn the alerts on again.
delete from orders.staff_devices;

alter table orders.staff_devices
  -- Its unique constraint goes with it.
  drop column push_token,
  -- Where to send, as given by the browser. Only the API knows which hosts are allowed.
  add column endpoint text not null
    check (endpoint ~ '^https://[!-~]+$' and length(endpoint) <= 2000),
  -- What the message is encrypted with, in base64url: a P-256 public key and a 16-byte secret.
  add column p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{87}$'),
  add column auth text not null check (auth ~ '^[A-Za-z0-9_-]{22}$'),
  -- One phone can serve several merchants of the same person. The endpoint goes first because it
  -- is also searched alone, when the phone changes hands or the push service says it is gone.
  add constraint staff_devices_endpoint_key unique (endpoint, merchant_id);

-- Whoever stops working for a merchant, or loses the phone they got in with, gets no more alerts
-- there, even if they come back later. Triggers, because deleting an account does not go through
-- the API. "security definer", because then they run as whoever deletes the auth user, who has no
-- access to this schema: without it, that deletion would fail.
create function orders.remove_devices_of_inactive_staff() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from orders.staff_devices where staff_member_id = new.id;
  return null;
end
$$;

-- Not "update of is_active": that would miss the change made by staff_members_deactivate_deleted.
create trigger staff_members_remove_devices
  after update on orders.staff_members
  for each row when (old.is_active and not new.is_active)
  execute function orders.remove_devices_of_inactive_staff();

-- Somebody without an account has only one phone: the one whose access ends here.
create function orders.remove_devices_of_revoked_access() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from orders.staff_devices where staff_member_id = new.staff_member_id;
  return null;
end
$$;

create trigger staff_access_remove_devices
  after update of revoked_at on orders.staff_access
  for each row when (old.revoked_at is null and new.revoked_at is not null)
  execute function orders.remove_devices_of_revoked_access();

-- When the task last became open, from which its alerts are counted. created_at is not enough: it
-- keeps the time the customer has been waiting when somebody claims the task and releases it.
alter table orders.service_tasks add column open_since timestamptz;
-- Not the time of this migration, which would make every old open task start alerting.
update orders.service_tasks set open_since = created_at;
alter table orders.service_tasks
  alter column open_since set default now(),
  alter column open_since set not null;

-- For the check of every merchant each minute, which only looks at the last half hour.
create index service_tasks_open_since_idx
  on orders.service_tasks (open_since) where status = 'open';
