-- Acceptance test, disposable production-schema clone only. Disable outgoing webhooks.
-- Requires the production scanner, notification tables and push RPC.
begin;
set local timezone = 'Asia/Makassar';
do $$
declare
  admin_id uuid := gen_random_uuid(); assignee uuid := gen_random_uuid(); other_member uuid := gen_random_uuid();
  project uuid := gen_random_uuid(); task uuid := gen_random_uuid(); device uuid := gen_random_uuid();
  tick timestamptz := date_trunc('second', statement_timestamp()) - interval '25 minutes';
  deadline timestamptz;
  notice uuid; claim uuid;
  milestone record;
begin
  if to_regprocedure('tracktify_notification_private.scan_deadline_reminders(timestamptz)') is null then
    raise exception 'Restore the actual private production functions before testing';
  end if;
  insert into auth.users(id,email) select id,id || '@example.invalid'
    from unnest(array[admin_id,assignee,other_member]) u(id);
  perform set_config('request.jwt.claims',json_build_object('sub',admin_id)::text,true);
  insert into public.projects(id,name,status)
  values(project,'Deadline compatibility','in_progress');
  insert into public.project_members(project_id,user_id,role) values
    (project,admin_id,'admin'), (project,assignee,'member'), (project,other_member,'member');
  insert into public.tasks(id,project_id,title,status)
  values(task,project,'Subtask','todo');
  insert into public.task_assignees(project_id,task_id,user_id) values(project,task,assignee);
  insert into public.push_devices(id,user_id,firebase_installation_id) values(device,assignee,'test-installation');

  -- One deadline supplies three distinct weekly milestones.
  deadline := tick + interval '7 days';
  update public.projects set due_date=deadline where id=project;
  update public.tasks set due_date=deadline where id=task;
  for milestone in select * from (values (21),(14),(7)) m(days_before) loop
    perform tracktify_notification_private.scan_deadline_reminders(
      deadline - make_interval(days => milestone.days_before));
    perform tracktify_notification_private.scan_deadline_reminders(
      deadline - make_interval(days => milestone.days_before));
    if (select count(*) from public.notifications n where n.project_id=project
      and n.type='deadline_weekly') <> (28-milestone.days_before)/7*5
      or (select count(*) from public.notifications n where n.project_id=project
        and n.type='deadline_weekly'
        and ((n.task_id is null and n.user_id in (admin_id,assignee,other_member))
          or (n.task_id=task and n.user_id in (admin_id,assignee)))
        and split_part(n.dedupe_key,':',1)=case when n.task_id is null then 'project' else 'task' end
        and split_part(n.dedupe_key,':',2)=coalesce(n.task_id,project)::text
        and split_part(n.dedupe_key,':',3)='deadline_weekly'
        and split_part(n.dedupe_key,':',4)=(extract(epoch from deadline)::bigint)::text
        and split_part(n.dedupe_key,':',5)=milestone.days_before::text
        and cardinality(string_to_array(n.dedupe_key,':'))=5) <> 5 then
      raise exception 'Weekly key, audience or duplicate at % days',milestone.days_before;
    end if;
  end loop;
  if (select count(distinct n.dedupe_key) from public.notifications n
    where n.project_id=project and n.type='deadline_weekly') <> 6 then
    raise exception 'Weekly milestone keys must differ for project and subtask';
  end if;

  for milestone in select * from (values
    (interval '24 hours','deadline_1d'),(interval '12 hours','deadline_12h'),
    (interval '1 hour','deadline_1h')) m(lead_time,kind) order by lead_time desc loop
    tick := date_trunc('second',statement_timestamp())-interval '25 minutes';
    deadline := tick + milestone.lead_time;
    update public.projects set due_date=deadline where id=project;
    update public.tasks set due_date=deadline where id=task;
    perform tracktify_notification_private.scan_deadline_reminders(tick);
    perform tracktify_notification_private.scan_deadline_reminders(tick);
    if (select count(*) from public.notifications n where n.project_id=project and n.type=milestone.kind) <> 5
      or (select count(*) from public.notifications n where n.project_id=project and n.type=milestone.kind
        and ((n.task_id is null and n.user_id in (admin_id,assignee,other_member))
          or (n.task_id=task and n.user_id in (admin_id,assignee)))
        and split_part(n.dedupe_key,':',1) = case when n.task_id is null then 'project' else 'task' end
        and split_part(n.dedupe_key,':',2) = coalesce(n.task_id,project)::text
        and split_part(n.dedupe_key,':',3) = milestone.kind
        and cardinality(string_to_array(n.dedupe_key,':')) = 4
        and split_part(n.dedupe_key,':',4) = (extract(epoch from deadline)::bigint)::text) <> 5 then
      raise exception 'Unexpected keys, duplicates or recipients for %',milestone.kind;
    end if;
    select n.id into strict notice from public.notifications n where n.project_id=project
      and n.task_id=task and n.type=milestone.kind and n.user_id=assignee;
    -- The scanner's p_now does not change the inbox created_at default.
    -- Model a webhook arriving 25 minutes after this notification was created.
    update public.notifications
    set created_at=statement_timestamp()-interval '25 minutes'
    where id=notice;
    if not exists (select from public.notifications n where n.id=notice
      and statement_timestamp()-n.created_at >= interval '25 minutes'
      and n.type=milestone.kind and n.task_id=task and n.user_id=assignee) then
      raise exception 'Delayed webhook fixture was not prepared for %',milestone.kind;
    end if;
    claim := gen_random_uuid();
    if public.claim_push_delivery(notice,device,assignee,'test-installation',claim) is distinct from 'send' then
      raise exception 'Still-valid queued % was skipped after 25 minutes',milestone.kind;
    end if;
    perform public.finish_push_delivery(notice,device,claim,true);
    if public.claim_push_delivery(notice,device,assignee,'test-installation',gen_random_uuid()) is distinct from 'skip' then
      raise exception 'Successful device received a second claim';
    end if;
  end loop;

end $$;
rollback;
