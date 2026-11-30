-- Semua function security definer supaya tidak terhalang RLS
-- (orang yang belum jadi anggota memang tidak boleh SELECT tabel projects).

begin;

-- 1. Kirim join request pakai kode
create or replace function public.join_by_code(p_code text)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_project_id uuid;
  v_req_id uuid;
  v_status text;
begin
  if v_uid is null then raise exception 'LOGIN_DIBUTUHKAN'; end if;

  select id into v_project_id from public.projects
   where invite_code = upper(trim(p_code));
  if v_project_id is null then raise exception 'KODE_TIDAK_DITEMUKAN'; end if;

  if exists (select 1 from public.project_members
              where project_id = v_project_id and user_id = v_uid) then
    raise exception 'SUDAH_ANGGOTA';
  end if;

  select id, status into v_req_id, v_status from public.join_requests
   where project_id = v_project_id and user_id = v_uid;

  if v_req_id is not null then
    if v_status = 'pending' then raise exception 'REQUEST_SUDAH_ADA'; end if;
    -- sebelumnya declined/approved tapi sudah keluar: ajukan lagi
    update public.join_requests set status = 'pending', created_at = now()
     where id = v_req_id;
    return v_req_id;
  end if;

  insert into public.join_requests (project_id, user_id)
  values (v_project_id, v_uid) returning id into v_req_id;
  return v_req_id;
end $$;

-- 2. Daftar request pending milik saya
create or replace function public.my_pending_requests()
returns table (id uuid, project_name text, invite_code text)
language sql stable security definer set search_path = '' as $$
  select r.id, p.name, p.invite_code
    from public.join_requests r
    join public.projects p on p.id = r.project_id
   where r.user_id = auth.uid() and r.status = 'pending'
   order by r.created_at desc;
$$;

-- 3. Cancel request
create or replace function public.cancel_join_request(p_id uuid)
returns void
language sql security definer set search_path = '' as $$
  delete from public.join_requests
   where id = p_id and user_id = auth.uid() and status = 'pending';
$$;

-- 4. Direct Invitations yang ditujukan ke email saya
create or replace function public.list_my_invitations()
returns table (id uuid, project_name text, invited_by_name text)
language sql stable security definer set search_path = '' as $$
  select i.id, p.name, coalesce(pr.full_name, pr.email)
    from public.project_invitations i
    join public.projects p on p.id = i.project_id
    left join public.profiles pr on pr.id = i.invited_by
   where i.status = 'pending'
     and lower(i.invited_email) = lower(auth.jwt() ->> 'email')
   order by i.created_at desc;
$$;

-- 5. Accept / Decline invitation
create or replace function public.respond_invitation(p_id uuid, p_accept boolean)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_inv public.project_invitations;
begin
  select * into v_inv from public.project_invitations
   where id = p_id and status = 'pending'
     and lower(invited_email) = lower(auth.jwt() ->> 'email')
   for update;
  if not found then raise exception 'UNDANGAN_TIDAK_VALID'; end if;

  if p_accept then
    insert into public.project_members (project_id, user_id, role)
    values (v_inv.project_id, auth.uid(), 'member')
    on conflict do nothing;
    update public.project_invitations set status = 'accepted' where id = p_id;
  else
    update public.project_invitations set status = 'declined' where id = p_id;
  end if;
end $$;

-- Hanya user login yang boleh memanggil
revoke all on function public.join_by_code(text)            from public, anon;
revoke all on function public.my_pending_requests()              from public, anon;
revoke all on function public.cancel_join_request(uuid)          from public, anon;
revoke all on function public.list_my_invitations()                   from public, anon;
revoke all on function public.respond_invitation(uuid, boolean)  from public, anon;
grant execute on function public.join_by_code(text)            to authenticated;
grant execute on function public.my_pending_requests()              to authenticated;
grant execute on function public.cancel_join_request(uuid)          to authenticated;
grant execute on function public.list_my_invitations()                   to authenticated;
grant execute on function public.respond_invitation(uuid, boolean)  to authenticated;

commit;