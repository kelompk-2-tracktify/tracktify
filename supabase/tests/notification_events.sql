-- Run in a disposable Supabase database as postgres, with outbound webhooks off.
begin;
create function pg_temp.expect_event(kind text, recipient uuid, project uuid, task uuid,
  invitation uuid, heading text, fragment text) returns void language plpgsql as $$
begin
  if (select count(*) from public.notifications where project_id = project) <> 1
     or not exists (select from public.notifications where project_id = project
       and type = kind and user_id = recipient and title = heading and strpos(body, fragment) > 0
       and task_id is not distinct from task and invitation_id is not distinct from invitation
       and not is_read and created_at is not null) then
    raise exception 'Wrong audience, content or multiplicity for %', kind;
  end if;
  delete from public.notifications where project_id = project;
end $$;

do $$
declare
  admin_id uuid := gen_random_uuid(); member_id uuid := gen_random_uuid();
  project uuid := gen_random_uuid(); task uuid := gen_random_uuid(); invitation uuid;
  email text := member_id || '@example.invalid';
begin
  insert into auth.users(id,email,email_confirmed_at) values
    (admin_id,admin_id || '@example.invalid',now()), (member_id,email,now());
  update public.profiles set full_name = 'Leader' where id = admin_id;
  update public.profiles set full_name = 'Member' where id = member_id;
  perform set_config('request.jwt.claims', json_build_object('sub',admin_id)::text,true);
  insert into public.projects(id,name) values(project,'Example');
  insert into public.project_members(project_id,user_id,role) values(project,admin_id,'admin');
  insert into public.project_invitations(project_id,invited_email,status) values(project,email,'declined');
  perform public.invite_by_email(project,email);
  select id into strict invitation from public.project_invitations where project_id=project and status='pending';
  perform pg_temp.expect_event('invited',member_id,project,null,invitation,'Task invitation','Leader invited you to Task "Example"');
  perform set_config('request.jwt.claims',json_build_object('sub',member_id,'email',email)::text,true);
  perform public.respond_invitation(invitation,true);
  perform pg_temp.expect_event('invite_accepted',admin_id,project,null,invitation,'Invitation accepted','Member accepted your invitation');
  update public.project_invitations set status='pending' where id=invitation;
  perform public.respond_invitation(invitation,true);
  perform set_config('request.jwt.claims',json_build_object('sub',admin_id)::text,true);
  update public.projects set description='Updated' where id=project;
  perform pg_temp.expect_event('project_edited',member_id,project,null,null,'Task updated','Example');
  update public.projects set status='completed' where id=project;
  perform pg_temp.expect_event('project_completed',member_id,project,null,null,'Task completed','Example');
  update public.projects set status='completed',created_at=now() where id=project;
  insert into public.tasks(id,project_id,title) values(task,project,'One');
  perform pg_temp.expect_event('task_created',member_id,project,task,null,'New Subtask','"One" in Task "Example"');
  update public.tasks set title='Two' where id=task;
  perform pg_temp.expect_event('task_edited',member_id,project,task,null,'Subtask updated','"Two" in Task "Example"');
  update public.tasks set status='completed' where id=task;
  perform pg_temp.expect_event('task_completed',member_id,project,task,null,'Subtask completed','Two');
  update public.tasks set status='completed',created_at=now() where id=task;
  delete from public.tasks where id=task;
  perform pg_temp.expect_event('task_deleted',member_id,project,task,null,'Subtask deleted','Two');
  delete from public.project_members where project_id=project and user_id=member_id;
  perform pg_temp.expect_event('member_removed',member_id,project,null,null,'Removed from Task','Your membership in Task "Example" has ended');
  insert into public.project_members(project_id,user_id,role) values(project,member_id,'member');
  perform set_config('request.jwt.claims',json_build_object('sub',member_id)::text,true);
  delete from public.project_members where project_id=project and user_id=member_id;
  perform pg_temp.expect_event('member_left',admin_id,project,null,null,'Member left','Member left Task "Example"');
  perform set_config('request.jwt.claims',json_build_object('sub',admin_id)::text,true);
  insert into public.project_members(project_id,user_id,role) values(project,member_id,'member');
  insert into public.tasks(id,project_id,title) values(task,project,'Cascade');
  perform pg_temp.expect_event('task_created',member_id,project,task,null,'New Subtask','Cascade');
  delete from public.projects where id=project;
  perform pg_temp.expect_event('project_deleted',member_id,project,null,null,'Task deleted','Example');
end $$;
rollback;
