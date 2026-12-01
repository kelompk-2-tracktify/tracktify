-- Apply after the Tracktify RLS baseline. Coordinate the client cutover:
-- date-only API writes cannot preserve a timestamp's time of day.
begin;

lock table public.projects, public.tasks in access exclusive mode;

do $$
declare
  target regclass;
  column_type oid;
begin
  foreach target in array array['public.projects'::regclass, 'public.tasks'::regclass] loop
    select a.atttypid into column_type from pg_catalog.pg_attribute a
    where a.attrelid = target and a.attname = 'due_date'
      and a.attnum > 0 and not a.attisdropped;

    if column_type = 'date'::regtype then
      -- DATE + TIME yields a timestamp without a zone. Interpret that wall
      -- clock in Makassar, independent of the session TimeZone. NULL stays NULL.
      execute format(
        'alter table %s alter column due_date type timestamptz
         using ((due_date + time ''23:59'') at time zone ''Asia/Makassar'')', target);
    elsif column_type = 'timestamptz'::regtype then
      continue;
    elsif column_type is null and target = 'public.tasks'::regclass then
      alter table public.tasks add column due_date timestamptz;
    else
      raise exception 'Unexpected %.due_date type: %', target,
        coalesce(pg_catalog.format_type(column_type, null), 'missing');
    end if;
  end loop;
end;
$$;

-- Keep the Orang 3 guard even on installations with the older baseline body.
create or replace function public.tasks_member_only_status() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if not public.is_admin(old.project_id)
     and (to_jsonb(new) - 'status') is distinct from (to_jsonb(old) - 'status') then
    raise exception 'HANYA_ADMIN';
  end if;
  return new;
end;
$$;

drop trigger if exists tasks_status_guard on public.tasks;
create trigger tasks_status_guard before update on public.tasks
for each row execute function public.tasks_member_only_status();

-- RESTRICT is intentional: unexpected dependent objects abort the transaction.
drop function if exists public.create_project_with_details(text, text, date, uuid[], text[]) restrict;

create or replace function public.create_project_with_details(
  p_name text,
  p_description text,
  p_due_date timestamptz,
  p_member_ids uuid[],
  p_subtasks text[]
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_creator_id uuid := auth.uid();
  v_project_id uuid := gen_random_uuid();
  v_constraint text;
begin
  if v_creator_id is null then
    raise exception 'Silakan login terlebih dahulu.' using errcode = '42501';
  end if;
  if p_name is null or p_name !~ '[^[:space:]]' then
    raise exception 'Nama proyek wajib diisi.' using errcode = '22023';
  end if;

  -- Satu percobaan awal dan maksimal lima pengulangan untuk benturan invite_code.
  for attempt in 0..5 loop
    begin
      insert into public.projects (id, name, description, due_date, created_by)
      values (v_project_id, p_name, p_description, p_due_date, v_creator_id);
      exit;
    exception when unique_violation then
      get stacked diagnostics v_constraint = constraint_name;
      if v_constraint <> 'projects_invite_code_key' or attempt = 5 then
        raise;
      end if;
    end;
  end loop;

  insert into public.project_members (project_id, user_id, role)
  values (v_project_id, v_creator_id, 'admin');

  insert into public.project_members (project_id, user_id, role)
  select distinct v_project_id, member_id, 'member'
  from unnest(p_member_ids) as members(member_id)
  where member_id <> v_creator_id;

  insert into public.tasks (project_id, title)
  select v_project_id, title
  from unnest(p_subtasks) as subtasks(title)
  where title ~ '[^[:space:]]';

  return v_project_id;
end;
$$;

revoke all on function public.create_project_with_details(text, text, timestamptz, uuid[], text[])
  from public, anon, service_role;
grant execute on function public.create_project_with_details(text, text, timestamptz, uuid[], text[])
  to authenticated;

do $$
begin
  if exists (
    select from pg_catalog.pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname = 'create_project_with_details'
      and p.oid <> 'public.create_project_with_details(text,text,timestamptz,uuid[],text[])'::regprocedure
  ) then
    raise exception 'Unexpected overload of public.create_project_with_details; review RPC signatures';
  end if;
end;
$$;

notify pgrst, 'reload schema';
commit;
