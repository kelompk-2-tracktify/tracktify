begin;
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
    if exists (select from public.project_members where project_id = new.project_id and user_id = recipient)
      then return null; end if;
    perform tracktify_notification_private.deliver(array[recipient], 'invited', 'Task invitation',
      format('%s invited you to Task "%s".', tracktify_notification_private.actor_name(actor), task_name),
      actor, new.project_id, invitation => new.id, delivery_key => tg_op || ':invitation:' || new.id);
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
        actor, new.project_id, invitation => new.id, delivery_key => tg_op || ':invitation:' || new.id);
    end if;
  end if;
  return null;
end;
$$;
revoke all on function tracktify_notification_private.invitation_event() from public, anon, authenticated, service_role;
commit;
