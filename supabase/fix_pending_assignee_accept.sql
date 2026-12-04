-- Apply after taskAssignee.sql and deadline_timestamps.sql.
-- Adds RLS policies only for the NOLOGIN assignment executor role.
-- Requires PostgreSQL 16+; run regression tests on a disposable database first.
BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = 'public.tasks'::pg_catalog.regclass
      AND a.attname = 'pending_assignee_ids'
      AND a.atttypid = 'uuid[]'::pg_catalog.regtype
      AND a.attnum > 0 AND NOT a.attisdropped
  ) THEN
    RAISE EXCEPTION 'Expected tasks.pending_assignee_ids uuid[] is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = 'public.task_assignees'::pg_catalog.regclass
      AND a.attname = 'is_required'
      AND a.atttypid = 'boolean'::pg_catalog.regtype
      AND a.attnum > 0 AND NOT a.attisdropped
  ) THEN
    RAISE EXCEPTION 'Expected task_assignees.is_required boolean is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = 'public.project_members'::pg_catalog.regclass
      AND t.tgname = 'trg_sync_pending_task_assignees'
      AND t.tgfoid = 'public.sync_pending_task_assignees()'::pg_catalog.regprocedure
      AND (t.tgtype & 5) = 5
      AND t.tgenabled <> 'D'
  ) THEN
    RAISE EXCEPTION 'Expected auto-assignment trigger is missing or disabled';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p
    WHERE p.oid = 'public.sync_pending_task_assignees()'::pg_catalog.regprocedure
      AND p.prosecdef
      AND pg_catalog.pg_get_userbyid(p.proowner)
          IN ('postgres', 'tracktify_assignment_executor')
  ) THEN
    RAISE EXCEPTION 'Expected SECURITY DEFINER auto-assignment function is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = 'public.tasks'::pg_catalog.regclass
      AND t.tgname = 'tasks_status_guard'
      AND t.tgfoid = 'public.tasks_member_only_status()'::pg_catalog.regprocedure
      AND (t.tgtype & 19) = 19
      AND t.tgenabled <> 'D'
  ) THEN
    RAISE EXCEPTION 'Expected tasks status guard trigger is missing or disabled';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = 'public.tasks'::pg_catalog.regclass
      AND NOT t.tgisinternal AND t.tgenabled <> 'D'
      AND (t.tgtype & 19) = 19
      AND t.tgname <> 'tasks_status_guard'
  ) THEN
    RAISE EXCEPTION 'Another BEFORE UPDATE task trigger requires review';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p
    WHERE p.oid = 'public.is_admin(uuid)'::pg_catalog.regprocedure
      AND p.proowner = 'postgres'::pg_catalog.regrole AND p.prosecdef
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_class c
    WHERE c.oid = 'public.project_members'::pg_catalog.regclass
      AND c.relrowsecurity
  ) THEN
    RAISE EXCEPTION 'Expected is_admin helper or project_members RLS is missing';
  END IF;
END;
$$;

-- Same result as the RLS baseline helper, with a fixed object lookup.
CREATE OR REPLACE FUNCTION public.is_admin(pid uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.project_members
    WHERE project_id = pid AND user_id = auth.uid() AND role = 'admin'
  );
$$;

-- This role owns only the trigger function. It cannot log in or bypass RLS.
DO $$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Apply assignment executor migration as postgres';
  END IF;
  IF current_setting('server_version_num')::integer < 160000 THEN
    RAISE EXCEPTION 'Assignment executor migration requires PostgreSQL 16 or newer';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles
                 WHERE rolname = 'tracktify_assignment_executor') THEN
    EXECUTE 'CREATE ROLE tracktify_assignment_executor NOLOGIN NOINHERIT NOBYPASSRLS';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles
    WHERE rolname = 'tracktify_assignment_executor'
      AND NOT rolcanlogin AND NOT rolinherit AND NOT rolbypassrls AND NOT rolsuper
      AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication
  ) OR pg_catalog.pg_has_role('authenticated', 'tracktify_assignment_executor', 'MEMBER')
    OR pg_catalog.pg_has_role('anon', 'tracktify_assignment_executor', 'MEMBER')
    OR pg_catalog.has_schema_privilege('tracktify_assignment_executor',
         'public', 'CREATE')
    OR EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members
               WHERE member = 'tracktify_assignment_executor'::pg_catalog.regrole)
    OR (SELECT count(*) FROM pg_catalog.pg_auth_members m
        WHERE m.roleid = 'tracktify_assignment_executor'::pg_catalog.regrole) <> 1
    OR NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_auth_members m
      WHERE m.roleid = 'tracktify_assignment_executor'::pg_catalog.regrole
        AND m.member = 'postgres'::pg_catalog.regrole
        AND m.grantor = pg_catalog.to_regrole('supabase_admin')
        AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option
    )
    OR EXISTS (
      SELECT 1 FROM pg_catalog.pg_auth_members m
      WHERE m.roleid = 'tracktify_assignment_executor'::pg_catalog.regrole
        AND (m.member = 'postgres'::pg_catalog.regrole
             AND m.grantor = pg_catalog.to_regrole('supabase_admin')
             AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)
            IS NOT TRUE
    ) THEN
    RAISE EXCEPTION 'Assignment executor role is unsafe';
  END IF;
END;
$$;

-- A custom Supabase role cannot be granted usable auth-schema access by
-- postgres. This narrowly scoped definer helper reads auth.uid().
CREATE OR REPLACE FUNCTION public.assignment_request_uid() RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT auth.uid();
$$;

-- Keep the updated task visible while its pending ID is removed. The caller
-- must be the required assignee or an admin of the same project.
CREATE OR REPLACE FUNCTION public.assignment_executor_can_read_task_after_assignment(
  p_task_id uuid, p_project_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT
    public.assignment_request_uid() IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM public.task_assignees a
      WHERE a.task_id = p_task_id
        AND a.project_id = p_project_id
        AND a.is_required IS TRUE
        AND (
          a.user_id = public.assignment_request_uid()
          OR public.is_admin(p_project_id)
        )
    );
$$;
ALTER FUNCTION public.assignment_executor_can_read_task_after_assignment(uuid, uuid)
  OWNER TO postgres;
REVOKE ALL ON FUNCTION public.assignment_executor_can_read_task_after_assignment(uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.assignment_executor_can_read_task_after_assignment(uuid, uuid)
  TO tracktify_assignment_executor;
REVOKE ALL ON FUNCTION public.assignment_request_uid() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assignment_request_uid()
  TO authenticated, tracktify_assignment_executor;
GRANT USAGE ON SCHEMA public TO tracktify_assignment_executor;
GRANT EXECUTE ON FUNCTION public.is_admin(uuid)
  TO tracktify_assignment_executor;
GRANT SELECT (id, project_id, pending_assignee_ids),
      UPDATE (pending_assignee_ids) ON public.tasks
  TO tracktify_assignment_executor;
GRANT SELECT (task_id, project_id, user_id, is_required),
      INSERT (task_id, project_id, user_id, is_required),
      UPDATE (is_required) ON public.task_assignees
  TO tracktify_assignment_executor;

DROP POLICY IF EXISTS tracktify_executor_tasks_select ON public.tasks;
CREATE POLICY tracktify_executor_tasks_select ON public.tasks
  FOR SELECT TO tracktify_assignment_executor
  USING ((pg_catalog.cardinality(pending_assignee_ids) > 0
          AND public.assignment_request_uid() IS NOT NULL AND
          (public.assignment_request_uid() = ANY(pending_assignee_ids) OR public.is_admin(project_id)))
         OR public.assignment_executor_can_read_task_after_assignment(id, project_id));
DROP POLICY IF EXISTS tracktify_executor_tasks_update ON public.tasks;
CREATE POLICY tracktify_executor_tasks_update ON public.tasks
  FOR UPDATE TO tracktify_assignment_executor
  USING (pg_catalog.cardinality(pending_assignee_ids) > 0
         AND public.assignment_request_uid() IS NOT NULL AND
         (public.assignment_request_uid() = ANY(pending_assignee_ids) OR public.is_admin(project_id)))
  WITH CHECK (true);
DROP POLICY IF EXISTS tracktify_executor_assignees_select ON public.task_assignees;
CREATE POLICY tracktify_executor_assignees_select ON public.task_assignees
  FOR SELECT TO tracktify_assignment_executor
  USING (public.assignment_request_uid() IS NOT NULL AND
         (user_id = public.assignment_request_uid() OR public.is_admin(project_id))
         AND EXISTS (SELECT 1 FROM public.tasks t
                     WHERE t.id = task_id AND t.project_id = task_assignees.project_id
                       AND user_id = ANY(t.pending_assignee_ids)));
DROP POLICY IF EXISTS tracktify_executor_assignees_insert ON public.task_assignees;
CREATE POLICY tracktify_executor_assignees_insert ON public.task_assignees
  FOR INSERT TO tracktify_assignment_executor
  WITH CHECK (is_required AND public.assignment_request_uid() IS NOT NULL AND
              (user_id = public.assignment_request_uid() OR public.is_admin(project_id))
              AND EXISTS (SELECT 1 FROM public.tasks t
                          WHERE t.id = task_id AND t.project_id = task_assignees.project_id
                            AND user_id = ANY(t.pending_assignee_ids)));
DROP POLICY IF EXISTS tracktify_executor_assignees_update ON public.task_assignees;
CREATE POLICY tracktify_executor_assignees_update ON public.task_assignees
  FOR UPDATE TO tracktify_assignment_executor
  USING (public.assignment_request_uid() IS NOT NULL AND
         (user_id = public.assignment_request_uid() OR public.is_admin(project_id))
         AND EXISTS (SELECT 1 FROM public.tasks t
                     WHERE t.id = task_id AND t.project_id = task_assignees.project_id
                       AND user_id = ANY(t.pending_assignee_ids)))
  WITH CHECK (is_required AND public.assignment_request_uid() IS NOT NULL AND
              (user_id = public.assignment_request_uid() OR public.is_admin(project_id))
              AND EXISTS (SELECT 1 FROM public.tasks t
                          WHERE t.id = task_id AND t.project_id = task_assignees.project_id
                            AND user_id = ANY(t.pending_assignee_ids)));

-- Use a separate postgres-granted membership; preserve Supabase's grant.
-- Both temporary privileges are removed below in the same transaction.
GRANT CREATE ON SCHEMA public TO tracktify_assignment_executor;
DO $$ BEGIN
  EXECUTE 'GRANT tracktify_assignment_executor TO postgres WITH SET TRUE, INHERIT FALSE GRANTED BY postgres';
  IF (SELECT count(*) FROM pg_catalog.pg_auth_members m
      WHERE m.roleid = 'tracktify_assignment_executor'::pg_catalog.regrole) <> 2
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_auth_members m
       WHERE m.roleid = 'tracktify_assignment_executor'::pg_catalog.regrole
         AND m.member = 'postgres'::pg_catalog.regrole
         AND m.grantor = pg_catalog.to_regrole('supabase_admin')
         AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_auth_members m
       WHERE m.roleid = 'tracktify_assignment_executor'::pg_catalog.regrole
         AND m.member = 'postgres'::pg_catalog.regrole
         AND m.grantor = 'postgres'::pg_catalog.regrole
         AND NOT m.admin_option AND NOT m.inherit_option AND m.set_option)
  THEN RAISE EXCEPTION 'Temporary executor membership was not isolated'; END IF;
END $$;
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p
    WHERE p.oid = to_regprocedure('public.sync_pending_task_assignees()')
      AND p.proowner <> 'tracktify_assignment_executor'::pg_catalog.regrole
  ) THEN
    ALTER FUNCTION public.sync_pending_task_assignees()
      OWNER TO tracktify_assignment_executor;
  END IF;
END;
$$;
SET ROLE tracktify_assignment_executor;

-- 2. Fungsi trigger otomatis saat member resmi bergabung ke project_members
CREATE OR REPLACE FUNCTION public.sync_pending_task_assignees()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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
    SET pending_assignee_ids = pg_catalog.array_remove(pending_assignee_ids, NEW.user_id)
    WHERE project_id = NEW.project_id
      AND NEW.user_id = ANY(pending_assignee_ids);

  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.sync_pending_task_assignees() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_pending_task_assignees() TO postgres;
RESET ROLE;
REVOKE CREATE ON SCHEMA public FROM tracktify_assignment_executor;
REVOKE tracktify_assignment_executor FROM postgres GRANTED BY postgres;

CREATE OR REPLACE FUNCTION public.tasks_member_only_status() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  v_actor uuid;
  v_targets uuid[];
  v_target uuid;
BEGIN
  -- The executor owns only sync_pending_task_assignees(). Infer the target
  -- from the one ID actually removed, rather than from the request actor.
  IF current_user = 'tracktify_assignment_executor' THEN
    v_actor := public.assignment_request_uid();
    SELECT pg_catalog.array_agg(DISTINCT candidate.id) INTO v_targets
    FROM pg_catalog.unnest(OLD.pending_assignee_ids) AS candidate(id)
    WHERE candidate.id IS NOT NULL
      AND NEW.pending_assignee_ids IS NOT DISTINCT FROM
          pg_catalog.array_remove(OLD.pending_assignee_ids, candidate.id);

    IF v_actor IS NOT NULL AND pg_catalog.cardinality(v_targets) = 1 THEN
      v_target := v_targets[1];
      IF (v_actor = v_target OR public.is_admin(OLD.project_id))
         AND (to_jsonb(NEW) - 'pending_assignee_ids') IS NOT DISTINCT FROM
             (to_jsonb(OLD) - 'pending_assignee_ids')
         AND EXISTS (
           SELECT 1 FROM public.task_assignees a
           WHERE a.task_id = OLD.id AND a.project_id = OLD.project_id
             AND a.user_id = v_target AND a.is_required
         ) THEN
        RETURN NEW;
      END IF;
    END IF;
    RAISE EXCEPTION 'HANYA_ADMIN';
  END IF;

  IF NOT public.is_admin(OLD.project_id)
     AND (to_jsonb(NEW) - 'status') IS DISTINCT FROM
         (to_jsonb(OLD) - 'status') THEN
    RAISE EXCEPTION 'HANYA_ADMIN';
  END IF;
  RETURN NEW;
END;
$$;

-- PostgreSQL 17 stores SET search_path = '' as search_path="" in proconfig.
-- Require exactly that one setting on each guarded function.
DO $$
DECLARE v_executor oid;
BEGIN
  SELECT oid INTO v_executor FROM pg_catalog.pg_roles
  WHERE rolname = 'tracktify_assignment_executor'
    AND NOT rolcanlogin AND NOT rolinherit AND NOT rolbypassrls AND NOT rolsuper
    AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication;
  IF v_executor IS NULL
     OR EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members WHERE member = v_executor)
     OR (SELECT count(*) FROM pg_catalog.pg_auth_members m
         WHERE m.roleid = v_executor) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_auth_members m
       WHERE m.roleid = v_executor AND m.member = 'postgres'::pg_catalog.regrole
         AND m.grantor = pg_catalog.to_regrole('supabase_admin')
         AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_auth_members m
       WHERE m.roleid = v_executor
         AND (m.member = 'postgres'::pg_catalog.regrole
              AND m.grantor = pg_catalog.to_regrole('supabase_admin')
              AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)
             IS NOT TRUE
     )
     OR EXISTS (SELECT 1 FROM pg_catalog.pg_class WHERE relowner = v_executor)
     OR pg_catalog.has_schema_privilege('tracktify_assignment_executor',
          'public', 'CREATE')
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.proowner = v_executor
         AND p.oid <> 'public.sync_pending_task_assignees()'::pg_catalog.regprocedure
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.sync_pending_task_assignees()'::pg_catalog.regprocedure
         AND p.proowner = v_executor AND p.prosecdef
         AND p.pronargs = 0
         AND p.prorettype = 'pg_catalog.trigger'::pg_catalog.regtype
         AND p.proconfig = ARRAY['search_path=""']::text[]
     )
     OR pg_catalog.has_function_privilege('authenticated',
          'public.sync_pending_task_assignees()', 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon',
          'public.sync_pending_task_assignees()', 'EXECUTE')
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.assignment_request_uid()'::pg_catalog.regprocedure
         AND p.proowner = 'postgres'::pg_catalog.regrole AND p.prosecdef
         AND p.proconfig = ARRAY['search_path=""']::text[]
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.assignment_executor_can_read_task_after_assignment(uuid,uuid)'::pg_catalog.regprocedure
         AND p.proowner = 'postgres'::pg_catalog.regrole AND p.prosecdef
         AND p.prolang = (SELECT oid FROM pg_catalog.pg_language WHERE lanname = 'sql')
         AND p.provolatile = 's' AND p.pronargs = 2
         AND p.proargtypes[0] = 'pg_catalog.uuid'::pg_catalog.regtype
         AND p.proargtypes[1] = 'pg_catalog.uuid'::pg_catalog.regtype
         AND p.prorettype = 'pg_catalog.bool'::pg_catalog.regtype
         AND p.proconfig = ARRAY['search_path=""']::text[]
     )
     OR NOT pg_catalog.has_function_privilege('tracktify_assignment_executor',
          'public.assignment_executor_can_read_task_after_assignment(uuid,uuid)', 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon',
          'public.assignment_executor_can_read_task_after_assignment(uuid,uuid)', 'EXECUTE')
     OR pg_catalog.has_function_privilege('authenticated',
          'public.assignment_executor_can_read_task_after_assignment(uuid,uuid)', 'EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p,
            LATERAL pg_catalog.aclexplode(p.proacl) acl
       WHERE p.oid = 'public.assignment_executor_can_read_task_after_assignment(uuid,uuid)'::pg_catalog.regprocedure
         AND acl.privilege_type = 'EXECUTE'
         AND acl.grantee NOT IN ('postgres'::pg_catalog.regrole, v_executor)
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_policy pol
       WHERE pol.polrelid = 'public.tasks'::pg_catalog.regclass
         AND pol.polname = 'tracktify_executor_tasks_select'
         AND pol.polcmd = 'r' AND pol.polroles = ARRAY[v_executor]::oid[]
         AND pg_catalog.pg_get_expr(pol.polqual, pol.polrelid)
             LIKE '%assignment_executor_can_read_task_after_assignment%'
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.is_admin(uuid)'::pg_catalog.regprocedure
         AND p.proowner = 'postgres'::pg_catalog.regrole AND p.prosecdef
         AND p.proconfig = ARRAY['search_path=""']::text[]
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.tasks_member_only_status()'::pg_catalog.regprocedure
         AND p.proowner = 'postgres'::pg_catalog.regrole AND NOT p.prosecdef
         AND p.proconfig = ARRAY['search_path=""']::text[]
     )
     OR NOT pg_catalog.has_function_privilege('tracktify_assignment_executor',
          'public.assignment_request_uid()', 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon',
          'public.assignment_request_uid()', 'EXECUTE')
     OR (SELECT count(*) FROM pg_catalog.pg_class c
         WHERE c.oid IN ('public.tasks'::pg_catalog.regclass,
                         'public.task_assignees'::pg_catalog.regclass)
           AND c.relrowsecurity) <> 2
     OR pg_catalog.has_table_privilege('tracktify_assignment_executor',
          'public.tasks', 'INSERT')
     OR pg_catalog.has_table_privilege('tracktify_assignment_executor',
          'public.tasks', 'DELETE')
     OR pg_catalog.has_table_privilege('tracktify_assignment_executor',
          'public.task_assignees', 'DELETE')
     OR pg_catalog.has_table_privilege('tracktify_assignment_executor',
          'public.tasks', 'TRUNCATE')
     OR pg_catalog.has_table_privilege('tracktify_assignment_executor',
          'public.task_assignees', 'TRUNCATE')
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_attribute a
       WHERE a.attrelid = 'public.tasks'::pg_catalog.regclass
         AND a.attnum > 0 AND NOT a.attisdropped
         AND a.attname NOT IN ('id', 'project_id', 'pending_assignee_ids')
         AND pg_catalog.has_column_privilege('tracktify_assignment_executor',
               'public.tasks', a.attname, 'SELECT')
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_attribute a
       WHERE a.attrelid = 'public.tasks'::pg_catalog.regclass
         AND a.attnum > 0 AND NOT a.attisdropped
         AND a.attname <> 'pending_assignee_ids'
         AND pg_catalog.has_column_privilege('tracktify_assignment_executor',
               'public.tasks', a.attname, 'UPDATE')
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_attribute a
       WHERE a.attrelid = 'public.task_assignees'::pg_catalog.regclass
         AND a.attnum > 0 AND NOT a.attisdropped
         AND a.attname <> 'is_required'
         AND pg_catalog.has_column_privilege('tracktify_assignment_executor',
               'public.task_assignees', a.attname, 'UPDATE')
     ) THEN
    RAISE EXCEPTION 'Assignment executor final privilege audit failed';
  END IF;
END;
$$;

-- Reject unrelated executor ownership, grants, or effective table access.
DO $executor_privileges$
DECLARE v_executor oid := 'tracktify_assignment_executor'::pg_catalog.regrole;
BEGIN
  IF EXISTS (
       SELECT 1 FROM (VALUES
         ('public.tasks'::pg_catalog.regclass, 'id', 'SELECT'),
         ('public.tasks'::pg_catalog.regclass, 'project_id', 'SELECT'),
         ('public.tasks'::pg_catalog.regclass, 'pending_assignee_ids', 'SELECT'),
         ('public.tasks'::pg_catalog.regclass, 'pending_assignee_ids', 'UPDATE'),
         ('public.task_assignees'::pg_catalog.regclass, 'task_id', 'SELECT'),
         ('public.task_assignees'::pg_catalog.regclass, 'project_id', 'SELECT'),
         ('public.task_assignees'::pg_catalog.regclass, 'user_id', 'SELECT'),
         ('public.task_assignees'::pg_catalog.regclass, 'is_required', 'SELECT'),
         ('public.task_assignees'::pg_catalog.regclass, 'task_id', 'INSERT'),
         ('public.task_assignees'::pg_catalog.regclass, 'project_id', 'INSERT'),
         ('public.task_assignees'::pg_catalog.regclass, 'user_id', 'INSERT'),
         ('public.task_assignees'::pg_catalog.regclass, 'is_required', 'INSERT'),
         ('public.task_assignees'::pg_catalog.regclass, 'is_required', 'UPDATE')
       ) AS required(relation_id, column_name, privilege_name)
       WHERE NOT pg_catalog.has_column_privilege(
         v_executor, required.relation_id, required.column_name,
         required.privilege_name)
     )
     OR NOT pg_catalog.has_function_privilege(
       v_executor, 'public.sync_pending_task_assignees()', 'EXECUTE')
     OR NOT pg_catalog.has_function_privilege(
       v_executor, 'public.is_admin(uuid)', 'EXECUTE')
     OR NOT pg_catalog.has_function_privilege(
       v_executor, 'public.assignment_request_uid()', 'EXECUTE')
     OR NOT pg_catalog.has_function_privilege(
       v_executor, 'public.assignment_executor_can_read_task_after_assignment(uuid,uuid)', 'EXECUTE')
     OR (SELECT count(*) FROM pg_catalog.pg_policy pol
         WHERE pol.polroles = ARRAY[v_executor]::oid[]
           AND pol.polname IN (
             'tracktify_executor_tasks_select',
             'tracktify_executor_tasks_update',
             'tracktify_executor_assignees_select',
             'tracktify_executor_assignees_insert',
             'tracktify_executor_assignees_update')) <> 5
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_namespace n WHERE n.nspowner = v_executor
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_namespace n,
            LATERAL pg_catalog.aclexplode(n.nspacl) acl
       WHERE acl.grantee = v_executor
         AND NOT (n.nspname = 'public' AND acl.privilege_type = 'USAGE')
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_namespace n
       WHERE n.nspname <> 'information_schema'
         AND n.nspname !~ '^pg_'
         AND pg_catalog.has_schema_privilege(v_executor, n.oid, 'CREATE')
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_database d
       WHERE pg_catalog.has_database_privilege(v_executor, d.oid, 'CREATE')
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p', 'v', 'f', 'm')
         AND (
           pg_catalog.has_table_privilege(v_executor, c.oid, 'DELETE')
           OR pg_catalog.has_table_privilege(v_executor, c.oid, 'TRUNCATE')
           OR pg_catalog.has_table_privilege(v_executor, c.oid, 'REFERENCES')
           OR pg_catalog.has_table_privilege(v_executor, c.oid, 'TRIGGER')
           OR pg_catalog.has_table_privilege(v_executor, c.oid, 'MAINTAIN')
           OR (c.relkind = 'm' AND
               pg_catalog.has_table_privilege(v_executor, c.oid, 'SELECT'))
         )
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_attribute a
       JOIN pg_catalog.pg_class c ON c.oid = a.attrelid
       JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p', 'v', 'f')
         AND a.attnum > 0 AND NOT a.attisdropped
         AND (
           (pg_catalog.has_column_privilege(v_executor, c.oid, a.attnum, 'SELECT')
             AND NOT (
               (c.oid = 'public.tasks'::pg_catalog.regclass AND
                a.attname IN ('id', 'project_id', 'pending_assignee_ids'))
               OR (c.oid = 'public.task_assignees'::pg_catalog.regclass AND
                   a.attname IN ('task_id', 'project_id', 'user_id', 'is_required'))
             ))
           OR (pg_catalog.has_column_privilege(v_executor, c.oid, a.attnum, 'INSERT')
               AND NOT (c.oid = 'public.task_assignees'::pg_catalog.regclass
                        AND a.attname IN
                          ('task_id', 'project_id', 'user_id', 'is_required')))
           OR (pg_catalog.has_column_privilege(v_executor, c.oid, a.attnum, 'UPDATE')
               AND NOT (
                 (c.oid = 'public.tasks'::pg_catalog.regclass
                  AND a.attname = 'pending_assignee_ids')
                 OR (c.oid = 'public.task_assignees'::pg_catalog.regclass
                     AND a.attname = 'is_required')
               ))
           OR pg_catalog.has_column_privilege(v_executor, c.oid, a.attnum,
                                               'REFERENCES')
         )
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relkind = 'S'
         AND (pg_catalog.has_sequence_privilege(v_executor, c.oid, 'USAGE')
              OR pg_catalog.has_sequence_privilege(v_executor, c.oid, 'SELECT')
              OR pg_catalog.has_sequence_privilege(v_executor, c.oid, 'UPDATE'))
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace,
            LATERAL pg_catalog.aclexplode(c.relacl) acl
       WHERE n.nspname <> 'public' AND acl.grantee = v_executor
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_default_acl d
       WHERE d.defaclrole = v_executor
          OR EXISTS (SELECT 1 FROM pg_catalog.aclexplode(d.defaclacl) acl
                     WHERE acl.grantee = v_executor)
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p,
            LATERAL pg_catalog.aclexplode(p.proacl) acl
       WHERE acl.grantee = v_executor
         AND NOT (
           p.oid IN ('public.sync_pending_task_assignees()'::pg_catalog.regprocedure,
                     'public.is_admin(uuid)'::pg_catalog.regprocedure,
                     'public.assignment_request_uid()'::pg_catalog.regprocedure,
                     'public.assignment_executor_can_read_task_after_assignment(uuid,uuid)'::pg_catalog.regprocedure)
           AND acl.privilege_type = 'EXECUTE'
         )
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_policy pol
       JOIN pg_catalog.pg_class c ON c.oid = pol.polrelid
       WHERE v_executor = ANY(pol.polroles)
         AND c.oid NOT IN ('public.tasks'::pg_catalog.regclass,
                           'public.task_assignees'::pg_catalog.regclass)
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_policy pol
       WHERE pol.polrelid IN ('public.tasks'::pg_catalog.regclass,
                              'public.task_assignees'::pg_catalog.regclass)
         AND (0::oid = ANY(pol.polroles) OR v_executor = ANY(pol.polroles))
         AND NOT (
           pol.polroles = ARRAY[v_executor]::oid[] AND pol.polpermissive
           AND ((pol.polrelid = 'public.tasks'::pg_catalog.regclass
                 AND ((pol.polname = 'tracktify_executor_tasks_select' AND pol.polcmd = 'r')
                      OR (pol.polname = 'tracktify_executor_tasks_update' AND pol.polcmd = 'w')))
             OR (pol.polrelid = 'public.task_assignees'::pg_catalog.regclass
                 AND ((pol.polname = 'tracktify_executor_assignees_select' AND pol.polcmd = 'r')
                      OR (pol.polname = 'tracktify_executor_assignees_insert' AND pol.polcmd = 'a')
                      OR (pol.polname = 'tracktify_executor_assignees_update' AND pol.polcmd = 'w'))))
         )
     ) THEN
    RAISE EXCEPTION 'Assignment executor has unrelated privileges';
  END IF;
END;
$executor_privileges$;

COMMIT;
