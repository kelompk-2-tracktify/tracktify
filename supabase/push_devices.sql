-- Apply once in SQL Editor after profiles exists. Independent of inbox SQL.
begin;
create schema tracktify_push_private;
revoke all on schema tracktify_push_private from public, anon, authenticated, service_role;

create table public.push_devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  firebase_installation_id text not null unique check (length(firebase_installation_id) between 1 and 128),
  platform text not null default 'android' check (platform = 'android'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);
create index push_devices_user_idx on public.push_devices(user_id, id);
alter table public.push_devices enable row level security;
revoke all on public.push_devices from public, anon, authenticated, service_role;
grant select, delete on public.push_devices to authenticated, service_role;
create policy push_read on public.push_devices for select to authenticated
  using (user_id = (select auth.uid()));
create policy push_insert on public.push_devices for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy push_update on public.push_devices for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy push_delete on public.push_devices for delete to authenticated
  using (user_id = (select auth.uid()));

-- Writes go through the RPC below. Knowing a FID cannot authorize a transfer.
-- The revision survives logout/deletion and orders writes across app restarts.
create table tracktify_push_private.installations (
  proof_hash bytea primary key,
  device_id uuid unique not null default gen_random_uuid(),
  revision bigint not null
);
revoke all on tracktify_push_private.installations from public, anon, authenticated, service_role;

create function public.sync_push_device(p_user uuid, p_fid text, p_proof text, p_revision bigint)
returns void language plpgsql security definer set search_path = '' as $$
declare device uuid;
begin
  if auth.uid() is null or p_user is distinct from auth.uid() then
    raise exception 'Session changed' using errcode = '42501';
  end if;
  if p_proof is null or p_proof !~ '^[A-Za-z0-9_-]{43}=$'
     or p_revision is null or p_revision < 1 then raise exception 'Invalid installation'; end if;
  insert into tracktify_push_private.installations as i(proof_hash, revision)
    values (sha256(convert_to(p_proof, 'UTF8')), p_revision)
    on conflict (proof_hash) do update set revision = excluded.revision
    where i.revision < excluded.revision returning device_id into device;
  if device is null then return; end if;
  if p_fid is null then
    delete from public.push_devices where id = device;
  else
    insert into public.push_devices(id,user_id,firebase_installation_id)
      values(device,p_user,p_fid)
      on conflict(id) do update set user_id = excluded.user_id,
        firebase_installation_id = excluded.firebase_installation_id,
        updated_at = now(), last_seen_at = now();
  end if;
end $$;
revoke all on function public.sync_push_device(uuid,text,text,bigint) from public, anon, authenticated, service_role;
grant execute on function public.sync_push_device(uuid,text,text,bigint) to authenticated;

-- Server-only claim for a specific inbox row and device. No inbox reads.
create table tracktify_push_private.deliveries (
  notification_id uuid not null, device_id uuid not null,
  claim uuid not null, lease_until timestamptz not null, sent boolean not null default false,
  primary key(notification_id, device_id)
);
revoke all on tracktify_push_private.deliveries from public, anon, authenticated, service_role;
create function public.claim_push_delivery(p_notification uuid,p_device uuid,p_user uuid,p_fid text,p_claim uuid)
returns text language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select from public.push_devices where id=p_device and user_id=p_user
    and firebase_installation_id=p_fid) then return 'skip'; end if;
  insert into tracktify_push_private.deliveries as d(notification_id,device_id,claim,lease_until)
    values(p_notification,p_device,p_claim,now()+interval '2 minutes')
    on conflict(notification_id,device_id) do update set claim=excluded.claim,lease_until=excluded.lease_until
    where not d.sent and d.lease_until <= now();
  if found then return 'send'; end if;
  if exists(select from tracktify_push_private.deliveries where notification_id=p_notification
    and device_id=p_device and sent) then return 'skip'; end if;
  return 'busy';
end $$;
create function public.finish_push_delivery(p_notification uuid,p_device uuid,p_claim uuid,p_sent boolean)
returns void language sql security definer set search_path = '' as $$
  update tracktify_push_private.deliveries set sent=p_sent, lease_until=now()
    where notification_id=p_notification and device_id=p_device and claim=p_claim and not sent;
$$;
revoke all on function public.claim_push_delivery(uuid,uuid,uuid,text,uuid),
  public.finish_push_delivery(uuid,uuid,uuid,boolean) from public, anon, authenticated, service_role;
grant execute on function public.claim_push_delivery(uuid,uuid,uuid,text,uuid),
  public.finish_push_delivery(uuid,uuid,uuid,boolean) to service_role;
commit;
