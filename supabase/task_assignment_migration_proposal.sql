-- Urutan penerapan:
-- 1. supabase/schema.sql
-- 2. supabase/rls.sql dari baseline origin/feature/RLS
-- 3. supabase/rls_orang3.sql
-- 4. Migrasi ini
-- Baseline memasang tasks_status_guard BEFORE UPDATE ON tasks FOR EACH ROW
-- yang memanggil tasks_member_only_status(). rls_orang3.sql mengganti isi
-- fungsi tersebut agar semua kolom selain status, termasuk due_date, terlindungi.
begin;

alter table public.tasks
  add column if not exists due_date date;

-- Default TRUE juga berlaku untuk seluruh penugasan yang sudah ada.
alter table public.task_assignees
  add column if not exists is_required boolean not null default true;

GRANT UPDATE ON TABLE public.task_assignees TO authenticated;

-- Kebijakan INSERT dan DELETE Admin dari baseline tetap berlaku.
drop policy if exists "assignees member insert optional" on public.task_assignees;
create policy "assignees member insert optional" on public.task_assignees
  for insert to authenticated
  with check (public.is_member(project_id) and user_id = auth.uid() and is_required = false);

drop policy if exists "assignees member delete optional" on public.task_assignees;
create policy "assignees member delete optional" on public.task_assignees
  for delete to authenticated
  using (public.is_member(project_id) and user_id = auth.uid() and is_required = false);

-- Periksa hak Admin pada proyek baris lama dan proyek baris hasil perubahan.
drop policy if exists "assignees admin update" on public.task_assignees;
create policy "assignees admin update" on public.task_assignees
  for update to authenticated
  using (public.is_admin(project_id))
  with check (public.is_admin(project_id));

do $$
begin
  if not exists (
    select 1
    from pg_catalog.pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'task_assignees'
  ) then
    alter publication supabase_realtime add table public.task_assignees;
  end if;
end;
$$;

commit;
