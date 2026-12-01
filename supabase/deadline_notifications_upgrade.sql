-- No schedule changes. See NOTIFICATION_UPGRADE.md before applying.
begin;
do $$
begin
  if exists (select from pg_proc where proname='scan_deadline_reminders'
    and oid <> coalesce(to_regprocedure('public.scan_deadline_reminders()')::oid, 0)) then
    raise exception 'Existing scanner in another schema or with other arguments: reconcile first';
  end if;
  if to_regprocedure('public.scan_deadline_reminders()') is not null and
     obj_description(to_regprocedure('public.scan_deadline_reminders()'), 'pg_proc')
       is distinct from 'Tracktify milestone scanner v1' and
     current_setting('tracktify.reviewed_scanner',true) is distinct from 'on' then
    raise exception 'Unknown scanner: review its signature, ownership, callers and delivery history before upgrade';
  end if;
end $$;

-- A milestone is due for 15 minutes after its threshold. Arithmetic uses
-- elapsed seconds so session timezone and DST cannot shift weekly milestones.
create or replace function tracktify_notification_private.due_milestone(deadline timestamptz, tick timestamptz)
returns table(kind text, seconds_before numeric, heading text, detail text)
language sql immutable strict set search_path = '' as $$
  with remaining as (select extract(epoch from deadline-tick) as seconds)
  select m.* from remaining r cross join lateral (values
    ('deadline_1d',86400::numeric,'Deadline in one day','is due in one day.'),
    ('deadline_12h',43200,'12-hour deadline reminder','is due in 12 hours.'),
    ('deadline_1h',3600,'Final hour','is due within the hour.'),
    ('deadline_weekly',604800*ceil(r.seconds/604800),'Weekly deadline reminder',
      format('is due in %s days.',(7*ceil(r.seconds/604800))::bigint))
  ) m(kind,seconds_before,heading,detail)
  where r.seconds > 0 and r.seconds <= m.seconds_before and r.seconds > m.seconds_before-900;
$$;

-- Optional object filters let a delayed webhook validate only its source.
create or replace function tracktify_notification_private.due_reminders(tick timestamptz,
  project_filter uuid default null, task_filter uuid default null)
returns table(project uuid, task uuid, recipients uuid[], kind text, heading text, message text, delivery_key text)
language sql stable set search_path = '' as $$
  with objects as (
    select p.id project, null::uuid task, p.due_date deadline, format('Task "%s"',p.name) label
    from public.projects p where p.status='in_progress' and p.due_date > tick and task_filter is null
      and (project_filter is null or p.id=project_filter)
    union all
    select p.id,t.id,t.due_date,format('Subtask "%s" in Task "%s"',t.title,p.name)
    from public.tasks t join public.projects p on p.id=t.project_id
    where p.status='in_progress' and t.status in ('todo','in_progress') and t.due_date > tick
      and (project_filter is null or p.id=project_filter) and (task_filter is null or t.id=task_filter)
  )
  select o.project,o.task,case when o.task is null then tracktify_notification_private.members(o.project)
    else tracktify_notification_private.subtask_reminder_users(o.project,o.task) end,
    m.kind,m.heading,o.label || ' ' || m.detail,
    concat_ws(':','deadline-v1',o.project,coalesce(o.task::text,'project'),
      (extract(epoch from o.deadline)*1000000)::bigint,m.seconds_before::bigint)
  from objects o cross join lateral tracktify_notification_private.due_milestone(o.deadline,tick) m;
$$;

create or replace function public.scan_deadline_reminders() returns void
language plpgsql security definer set search_path = '' as $$
declare reminder record;
begin
  for reminder in select * from tracktify_notification_private.due_reminders(statement_timestamp()) loop
    perform tracktify_notification_private.deliver(reminder.recipients,reminder.kind,reminder.heading,
      reminder.message,null,reminder.project,reminder.task,delivery_key => reminder.delivery_key);
  end loop;
end $$;
comment on function public.scan_deadline_reminders() is 'Tracktify milestone scanner v1';

revoke all on function tracktify_notification_private.due_milestone(timestamptz,timestamptz),
  tracktify_notification_private.due_reminders(timestamptz,uuid,uuid),public.scan_deadline_reminders()
  from public,anon,authenticated,service_role;

-- Preserve the existing device lease and replay semantics. Check current
-- eligibility before claiming a queued reminder, including on webhook retry.
create or replace function public.claim_push_delivery(p_notification uuid,p_device uuid,p_user uuid,p_fid text,p_claim uuid)
returns text language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select from public.notifications n where n.id=p_notification and n.user_id=p_user
    and (n.type not in ('deadline_1d','deadline_12h','deadline_1h','deadline_weekly') or exists (
      select from tracktify_notification_private.due_reminders(statement_timestamp(),n.project_id,n.task_id) r
      where r.delivery_key=n.dedupe_key and r.kind=n.type and n.user_id=any(r.recipients)
    ))) then return 'skip'; end if;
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
commit;
