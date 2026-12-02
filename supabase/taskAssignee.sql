-- 1. Tambah kolom penampung calon assignee wajib pada tabel tasks
ALTER TABLE public.tasks
ADD COLUMN IF NOT EXISTS pending_assignee_ids uuid[] NOT NULL DEFAULT '{}';

-- 2. Fungsi trigger otomatis saat member resmi bergabung ke project_members
CREATE OR REPLACE FUNCTION public.sync_pending_task_assignees()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.role = 'member' THEN
    -- Masukkan member ke task_assignees sebagai Wajib (is_required = true)
    INSERT INTO public.task_assignees (task_id, project_id, user_id, is_required)
    SELECT id, project_id, NEW.user_id, true
    FROM public.tasks
    WHERE project_id = NEW.project_id
      AND NEW.user_id = ANY(pending_assignee_ids)
    ON CONFLICT (task_id, user_id) DO UPDATE
    SET is_required = true;

    -- Bersihkan user_id dari pending_assignee_ids setelah berhasil dipindahkan
    UPDATE public.tasks
    SET pending_assignee_ids = array_remove(pending_assignee_ids, NEW.user_id)
    WHERE project_id = NEW.project_id
      AND NEW.user_id = ANY(pending_assignee_ids);
  END IF;

  RETURN NEW;
END;
$$;

-- 3. Pasang trigger pada tabel project_members
DROP TRIGGER IF EXISTS trg_sync_pending_task_assignees ON public.project_members;
CREATE TRIGGER trg_sync_pending_task_assignees
AFTER INSERT ON public.project_members
FOR EACH ROW
EXECUTE FUNCTION public.sync_pending_task_assignees();