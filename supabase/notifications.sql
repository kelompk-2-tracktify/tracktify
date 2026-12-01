-- Apply after deadline_timestamps.sql. This migration installs no cron job.
begin;

-- Dedicated namespace for notification internals; keep it outside exposed API schemas.
create schema if not exists tracktify_notification_private;
revoke all on schema tracktify_notification_private from public, anon, authenticated, service_role;

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  type text not null,
  title text not null,
  body text not null,
  actor_id uuid references public.profiles(id) on delete set null,
  -- Historical identifiers survive deletion of the source row.
  project_id uuid,
  task_id uuid,
  invitation_id uuid,
  is_read boolean not null default false,
  dedupe_key text,
  created_at timestamptz not null default now()
);

alter table public.notifications drop constraint if exists notifications_type_check;
alter table public.notifications add constraint notifications_type_check check (type in (
  'deadline_1d', 'deadline_12h', 'deadline_1h', 'deadline_weekly',
  'invited', 'invite_accepted', 'project_completed', 'task_completed',
  'member_left', 'member_removed', 'task_created', 'project_deleted',
  'task_deleted', 'project_edited', 'task_edited'
));
create index if not exists notifications_inbox_idx
  on public.notifications (user_id, created_at desc, id desc);
create index if not exists notifications_unread_idx
  on public.notifications (user_id, created_at desc) where not is_read;
create unique index if not exists notifications_dedupe_idx
  on public.notifications (user_id, dedupe_key) where dedupe_key is not null;

alter table public.notifications enable row level security;
revoke all on table public.notifications from public, anon, authenticated, service_role;
-- Table-level REVOKE alone does not remove existing column-specific grants.
revoke all (id, user_id, type, title, body, actor_id, project_id, task_id,
            invitation_id, is_read, dedupe_key, created_at)
  on public.notifications from public, anon, authenticated, service_role;
grant select, delete, update (is_read) on public.notifications to authenticated;

drop policy if exists notifications_read_own on public.notifications;
drop policy if exists notifications_update_own on public.notifications;
drop policy if exists notifications_delete_own on public.notifications;
-- An older permissive policy could be ORed with the policies below.
do $$
begin
  if exists (select from pg_catalog.pg_policy where polrelid = 'public.notifications'::regclass) then
    raise exception 'Unrecognized policy on public.notifications: review policies before migrating';
  end if;
end;
$$;
create policy notifications_read_own on public.notifications for select to authenticated
  using (user_id = (select auth.uid()));
create policy notifications_update_own on public.notifications for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy notifications_delete_own on public.notifications for delete to authenticated
  using (user_id = (select auth.uid()));

-- Preserve a keyed delivery even when a recipient deletes their inbox row.
create table if not exists tracktify_notification_private.deliveries (
  user_id uuid references public.profiles(id) on delete cascade,
  dedupe_key text,
  primary key (user_id, dedupe_key)
);
-- The public invitation row alone does not attest who originally inserted it.
-- Record authenticated provenance even if its recipient has not registered yet.
create table if not exists tracktify_notification_private.invitation_senders (
  invitation_id uuid primary key references public.project_invitations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade
);
revoke all on tracktify_notification_private.deliveries,
              tracktify_notification_private.invitation_senders
  from public, anon, authenticated, service_role;

create or replace function tracktify_notification_private.actor_name(p_actor uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select nullif(left(btrim(p.full_name), 100), '')
                   from public.profiles p where p.id = p_actor), 'A team member');
$$;

create or replace function tracktify_notification_private.members(p_project uuid, admins_only boolean default false)
returns uuid[] language sql stable security definer set search_path = '' as $$
  select array(select m.user_id from public.project_members m where m.project_id = p_project
               and (not admins_only or m.role = 'admin'));
$$;

-- Only Subtask reminders use this narrower audience. Both assignment modes count.
create or replace function tracktify_notification_private.subtask_reminder_users(p_project uuid, p_task uuid)
returns uuid[] language sql stable security definer set search_path = '' as $$
  select array(select m.user_id from public.project_members m
               where m.project_id = p_project and (m.role = 'admin' or exists (
                 select from public.task_assignees a where a.project_id = p_project
                   and a.task_id = p_task and a.user_id = m.user_id)));
$$;

create or replace function tracktify_notification_private.deliver(
  recipients uuid[], kind text, heading text, message text, actor uuid,
  project uuid, task uuid default null, invitation uuid default null, delivery_key text default null
) returns void language sql security definer set search_path = '' as $$
  with audience as (
    select distinct u.id from unnest(recipients) as u(id)
    where u.id is not null and u.id is distinct from actor
  ), claimed as (
    insert into tracktify_notification_private.deliveries (user_id, dedupe_key)
    select id, delivery_key from audience where delivery_key is not null
    on conflict (user_id, dedupe_key) do nothing returning user_id
  )
  insert into public.notifications (user_id, type, title, body, actor_id, project_id, task_id, invitation_id, dedupe_key)
  select r.id, kind, heading, message, actor, project, task, invitation, delivery_key
  from (select id from audience where delivery_key is null union all select user_id from claimed) r;
$$;

create or replace function tracktify_notification_private.invitation_event()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  recipient uuid;
  sender uuid;
  task_name text;
begin
  if actor is null then return null; end if;
  select p.name into task_name from public.projects p where p.id = new.project_id;
  if tg_op = 'INSERT' then
    if new.status <> 'pending' or actor is distinct from new.invited_by
       or not public.is_admin(new.project_id) then return null; end if;

    insert into tracktify_notification_private.invitation_senders (invitation_id, sender_id)
    values (new.id, actor);
    -- Require an unambiguous, verified account. Use the same case matching as respond_invitation.
    select (array_agg(u.id))[1] into recipient from auth.users u
      where lower(u.email) = lower(new.invited_email) and u.email_confirmed_at is not null
        and u.deleted_at is null
      having count(*) = 1;
    if not found or not exists (select from public.profiles p where p.id = recipient)
      then return null; end if;
    perform tracktify_notification_private.deliver(array[recipient], 'invited', 'Task invitation',
      format('%s invited you to Task "%s".', tracktify_notification_private.actor_name(actor), task_name),
      actor, new.project_id, invitation => new.id);
  elsif old.status = 'pending' and new.status = 'accepted' then
    if (new.id, new.project_id, new.invited_email, new.invited_by) is distinct from
       (old.id, old.project_id, old.invited_email, old.invited_by) then return null; end if;
    if not exists (select from auth.users u where u.id = actor and u.email_confirmed_at is not null
                   and u.deleted_at is null and lower(u.email) = lower(old.invited_email))
       or not public.is_member(new.project_id) then return null; end if;
    select s.sender_id into sender from tracktify_notification_private.invitation_senders s
      join public.project_members m on m.user_id = s.sender_id
      where s.invitation_id = new.id and s.sender_id = old.invited_by
        and m.project_id = new.project_id and m.role = 'admin';
    if found then
      perform tracktify_notification_private.deliver(array[sender], 'invite_accepted', 'Invitation accepted',
        format('%s accepted your invitation to Task "%s".', tracktify_notification_private.actor_name(actor), task_name),
        actor, new.project_id, invitation => new.id);
    end if;
  end if;
  return null;
end;
$$;

create or replace function tracktify_notification_private.project_event()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  kind text;
  heading text;
  task_name text;
begin
  -- BEFORE DELETE must always return OLD, including for maintenance without a JWT.
  if actor is not null and public.is_admin(old.id) then
    if tg_op = 'DELETE' then
      kind := 'project_deleted'; heading := 'Task deleted'; task_name := old.name;
    elsif new.status = 'completed' and old.status is distinct from new.status then
      kind := 'project_completed'; heading := 'Task completed'; task_name := new.name;
    elsif (old.name, old.description, old.due_date, old.status) is distinct from
          (new.name, new.description, new.due_date, new.status) then
      kind := 'project_edited'; heading := 'Task updated'; task_name := new.name;
    end if;
    if kind is not null then
      perform tracktify_notification_private.deliver(tracktify_notification_private.members(old.id),
        kind, heading, format('%s: "%s" (%s).', heading, task_name, tracktify_notification_private.actor_name(actor)),
        actor, old.id);
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return null;
end;
$$;

create or replace function tracktify_notification_private.subtask_event()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  item public.tasks%rowtype;
  project_name text;
  kind text;
  heading text;
begin
  if actor is null then return null; end if;
  if tg_op = 'DELETE' then
    item := old;
    kind := 'task_deleted'; heading := 'Subtask deleted';
  else
    item := new;
    if tg_op = 'INSERT' then
      kind := 'task_created'; heading := 'New Subtask';
    elsif new.status = 'completed' and old.status is distinct from new.status then
      kind := 'task_completed'; heading := 'Subtask completed';
    elsif (old.title, old.description, old.due_date, old.status) is distinct from
          (new.title, new.description, new.due_date, new.status) then
      kind := 'task_edited'; heading := 'Subtask updated';
    else
      return null;
    end if;
  end if;

  -- This AFTER trigger sees no parent row when the project FK caused the delete.
  select p.name into project_name from public.projects p where p.id = item.project_id;
  if not found or not public.is_member(item.project_id) then return null; end if;
  perform tracktify_notification_private.deliver(tracktify_notification_private.members(item.project_id),
    kind, heading, format('%s: "%s" in Task "%s" (%s).', heading, item.title, project_name,
      tracktify_notification_private.actor_name(actor)), actor, item.project_id, item.id);
  return null;
end;
$$;

create or replace function tracktify_notification_private.member_event()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  project_name text;
begin
  if actor is null or old.role <> 'member' then return null; end if;
  -- Either parent can cascade: project deletion AND profile/account deletion.
  select p.name into project_name from public.projects p where p.id = old.project_id;
  if not found or not exists (select from public.profiles p where p.id = old.user_id)
    then return null; end if;

  if actor = old.user_id then
    perform tracktify_notification_private.deliver(tracktify_notification_private.members(old.project_id, true),
      'member_left', 'Member left', format('%s left Task "%s".', tracktify_notification_private.actor_name(actor),
      project_name), actor, old.project_id);
  elsif public.is_admin(old.project_id) then
    perform tracktify_notification_private.deliver(array[old.user_id], 'member_removed', 'Removed from Task',
      format('Your membership in Task "%s" has ended.', project_name), actor, old.project_id);
  end if;
  return null;
end;
$$;

-- Scope ACL changes to these functions, including grants inherited from default privileges.
revoke all on function
  tracktify_notification_private.actor_name(uuid),
  tracktify_notification_private.members(uuid, boolean),
  tracktify_notification_private.subtask_reminder_users(uuid, uuid),
  tracktify_notification_private.deliver(uuid[], text, text, text, uuid, uuid, uuid, uuid, text),
  tracktify_notification_private.invitation_event(),
  tracktify_notification_private.project_event(),
  tracktify_notification_private.subtask_event(),
  tracktify_notification_private.member_event()
from public, anon, authenticated, service_role;

drop trigger if exists notification_invitation on public.project_invitations;
create trigger notification_invitation after insert or update of status on public.project_invitations
for each row execute function tracktify_notification_private.invitation_event();

drop trigger if exists notification_project_update on public.projects;
create trigger notification_project_update after update on public.projects
for each row execute function tracktify_notification_private.project_event();

drop trigger if exists notification_project_delete on public.projects;
create trigger notification_project_delete before delete on public.projects
for each row execute function tracktify_notification_private.project_event();

drop trigger if exists notification_subtask on public.tasks;
create trigger notification_subtask after insert or update or delete on public.tasks
for each row execute function tracktify_notification_private.subtask_event();

drop trigger if exists notification_member_delete on public.project_members;
create trigger notification_member_delete after delete on public.project_members
for each row execute function tracktify_notification_private.member_event();

-- Subscribe only to recipient-filtered INSERT/UPDATE. For DELETE on another
-- device, re-fetch the RLS-scoped inbox on resume/reconnect; do not subscribe
-- to unfiltered DELETE or enable REPLICA IDENTITY FULL for inbox payloads.
do $$
begin
  if not exists (select from pg_catalog.pg_publication where pubname = 'supabase_realtime') then
    raise exception 'Missing supabase_realtime publication; configure Realtime before applying notifications.sql';
  end if;
  if not exists (select from pg_catalog.pg_publication_tables where pubname = 'supabase_realtime'
                 and schemaname = 'public' and tablename = 'notifications') then
    alter publication supabase_realtime add table public.notifications;
  end if;
end;
$$;

commit;