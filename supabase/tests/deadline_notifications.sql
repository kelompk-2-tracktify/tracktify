-- Disposable database only. The normal scanner can see all active projects.
begin;
set local timezone='Asia/Makassar';
do $$
declare
  a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
  p uuid:=gen_random_uuid(); t uuid:=gen_random_uuid(); device uuid:=gen_random_uuid();
  tick timestamptz:=statement_timestamp(); milestone record; notice uuid;
begin
  insert into auth.users(id,email) select id,id||'@example.invalid' from unnest(array[a,b,c]) u(id);
  perform set_config('request.jwt.claims',json_build_object('sub',a)::text,true);
  insert into public.projects(id,name) values(p,'Example');
  insert into public.project_members(project_id,user_id,role) values(p,a,'admin'),(p,b,'member'),(p,c,'member');
  insert into public.tasks(id,project_id,title) values(t,p,'Example subtask');
  insert into public.task_assignees(project_id,task_id,user_id) values(p,t,b);
  insert into public.push_devices(id,user_id,firebase_installation_id) values(device,b,'test-installation');
  update public.projects set due_date=tick+interval '21 days' where id=p;
  if (select count(distinct r.delivery_key) from generate_series(0,2) week_no
    cross join lateral tracktify_notification_private.due_reminders(
      tick+week_no*interval '7 days',p,null) r where r.kind='deadline_weekly')<>3 then
    raise exception 'Weekly milestones collided for the same unchanged deadline'; end if;
  for milestone in select * from (values
    (interval '21 days','deadline_weekly','21 days'),(interval '14 days','deadline_weekly','14 days'),
    (interval '7 days','deadline_weekly','7 days'),(interval '24 hours','deadline_1d','one day'),
    (interval '12 hours','deadline_12h','12 hours'),(interval '1 hour','deadline_1h','the hour')
  ) m(offset_time,kind,fragment) loop
    update public.projects set due_date=tick+milestone.offset_time-interval '2 minutes' where id=p;
    update public.tasks set due_date=tick+milestone.offset_time-interval '2 minutes' where id=t;
    perform public.scan_deadline_reminders();
    perform public.scan_deadline_reminders();
    if (select count(*) from public.notifications where project_id=p and type like 'deadline%')<>5
      or (select count(*) from public.notifications where project_id=p and type=milestone.kind
        and strpos(body,milestone.fragment)>0 and title<>'' and actor_id is null and not is_read
        and ((task_id is null and user_id in (a,b,c)) or (task_id=t and user_id in (a,b))))<>5 then
      raise exception 'Audience, message or deduplication failed for %',milestone;
    end if;
    select id into strict notice from public.notifications where project_id=p and type=milestone.kind and task_id=t and user_id=b;
    if public.claim_push_delivery(notice,device,b,'test-installation',gen_random_uuid())<>'send' then
      raise exception 'Fresh reminder was skipped'; end if;
    update public.tasks set due_date=due_date+interval '1 minute' where id=t;
    if public.claim_push_delivery(notice,device,b,'test-installation',gen_random_uuid())<>'skip' then
      raise exception 'Rescheduled push was claimed'; end if;
    delete from public.notifications where project_id=p and type like 'deadline%';
    perform public.scan_deadline_reminders();
    if (select count(*) from public.notifications where project_id=p and type=milestone.kind)<>2 then
      raise exception 'Changed timestamp must re-arm only subtask recipients'; end if;
    delete from public.notifications where project_id=p and type like 'deadline%';
  end loop;
  update public.tasks set due_date=tick+interval '1 hour',status='completed' where id=t;
  update public.projects set due_date=tick-interval '1 second' where id=p;
  perform public.scan_deadline_reminders();
  update public.tasks set status='todo' where id=t;
  update public.projects set status='completed',due_date=tick+interval '1 hour' where id=p;
  perform public.scan_deadline_reminders();
  update public.projects set status='in_progress',due_date=null where id=p;
  update public.tasks set due_date=tick-interval '1 second' where id=t;
  perform public.scan_deadline_reminders();
  if exists(select from public.notifications where project_id=p and type like 'deadline%') then
    raise exception 'Inactive, expired or null deadline produced a reminder'; end if;
end $$;
rollback;
