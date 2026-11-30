begin;

create or replace function public.approve_join_request(p_request_id uuid)
returns void language plpgsql security invoker set search_path = ''
as $$
declare
  request public.join_requests%rowtype;
begin
  select r.* into request from public.join_requests r
    where r.id = p_request_id and r.status = 'pending'
      and auth.uid() is not null and public.is_admin(r.project_id)
    for update;
  if not found then
    raise exception 'Request is unavailable or already decided.';
  end if;

  insert into public.project_members (project_id, user_id, role)
    values (request.project_id, request.user_id, 'member')
    on conflict (project_id, user_id) do nothing;

  update public.join_requests set status = 'approved' where id = request.id;
  if not found then
    raise exception 'Request could not be approved.';
  end if;
end;
$$;

revoke all on function public.approve_join_request(uuid) from public, anon, service_role;
grant execute on function public.approve_join_request(uuid) to authenticated;

commit;
