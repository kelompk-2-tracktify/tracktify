begin;

create or replace function public.invite_by_email(p_project_id uuid, p_email text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(trim(p_email));
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;

  if not public.is_admin(p_project_id) then raise exception 'NOT_ADMIN'; end if;

  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'INVALID_EMAIL';
  end if;

  -- sudah jadi anggota?
  if exists (
    select 1
      from public.project_members m
      join public.profiles p on p.id = m.user_id
     where m.project_id = p_project_id and lower(p.email) = v_email
  ) then
    raise exception 'ALREADY_MEMBER';
  end if;

  -- undangan pending ke email yang sama?
  if exists (
    select 1 from public.project_invitations
     where project_id = p_project_id
       and lower(invited_email) = v_email
       and status = 'pending'
  ) then
    raise exception 'ALREADY_INVITED';
  end if;

  insert into public.project_invitations (project_id, invited_email, invited_by)
  values (p_project_id, v_email, auth.uid());
end $$;

revoke all on function public.invite_by_email(uuid, text) from public, anon;
grant execute on function public.invite_by_email(uuid, text) to authenticated;

commit;