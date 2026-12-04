-- Run against a disposable database with the full Tracktify schema and
-- fix_pending_assignee_accept.sql applied. Roll back all fixture data.
BEGIN;

-- Show the actual PostgreSQL catalog representation before asserting it.
SELECT p.oid::pg_catalog.regprocedure AS function_name, p.proconfig
FROM pg_catalog.pg_proc p
WHERE p.oid IN (
  'public.sync_pending_task_assignees()'::pg_catalog.regprocedure,
  'public.tasks_member_only_status()'::pg_catalog.regprocedure,
  'public.is_admin(uuid)'::pg_catalog.regprocedure,
  'public.assignment_request_uid()'::pg_catalog.regprocedure,
  'public.assignment_executor_can_read_task_after_assignment(uuid,uuid)'::pg_catalog.regprocedure
)
ORDER BY p.oid::pg_catalog.regprocedure::text;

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
     OR pg_catalog.pg_has_role('authenticated', 'tracktify_assignment_executor', 'MEMBER')
     OR pg_catalog.pg_has_role('anon', 'tracktify_assignment_executor', 'MEMBER')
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
     OR NOT pg_catalog.has_function_privilege('tracktify_assignment_executor',
          'public.assignment_request_uid()', 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon',
          'public.assignment_request_uid()', 'EXECUTE')
     OR (SELECT count(*) FROM pg_catalog.pg_class c
         WHERE c.oid IN ('public.tasks'::pg_catalog.regclass,
                         'public.task_assignees'::pg_catalog.regclass)
           AND c.relrowsecurity) <> 2
     OR (SELECT count(*) FROM pg_catalog.pg_policies p
         WHERE p.schemaname = 'public'
           AND p.policyname IN (
             'tracktify_executor_tasks_select',
             'tracktify_executor_tasks_update',
             'tracktify_executor_assignees_select',
             'tracktify_executor_assignees_insert',
             'tracktify_executor_assignees_update')) <> 5
     OR NOT pg_catalog.has_column_privilege('tracktify_assignment_executor',
          'public.tasks', 'pending_assignee_ids', 'UPDATE')
     OR NOT pg_catalog.has_column_privilege('tracktify_assignment_executor',
          'public.tasks', 'id', 'SELECT')
     OR NOT pg_catalog.has_column_privilege('tracktify_assignment_executor',
          'public.task_assignees', 'is_required', 'UPDATE')
     OR NOT pg_catalog.has_column_privilege('tracktify_assignment_executor',
          'public.task_assignees', 'task_id', 'INSERT')
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.tasks_member_only_status()'::pg_catalog.regprocedure
         AND p.proowner = 'postgres'::pg_catalog.regrole AND NOT p.prosecdef
         AND p.proconfig = ARRAY['search_path=""']::text[]
     )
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
    RAISE EXCEPTION 'Assignment executor ownership or privileges are unsafe';
  END IF;
END $$;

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

CREATE TEMP TABLE invitation_cases (
  kind text PRIMARY KEY,
  user_id uuid NOT NULL,
  email text NOT NULL,
  invitation_id uuid NOT NULL
);
GRANT SELECT ON invitation_cases TO authenticated;

DO $$
DECLARE
  admin_id uuid := gen_random_uuid();
  project_id uuid := gen_random_uuid();
  person_id uuid;
  person_email text;
  case_kind text;
  invitation_id uuid;
BEGIN
  INSERT INTO auth.users(id, email, email_confirmed_at)
  VALUES (admin_id, admin_id || '@example.invalid', now());
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', admin_id, 'email', admin_id || '@example.invalid')::text, true);
  IF public.assignment_request_uid() IS DISTINCT FROM admin_id THEN
    RAISE EXCEPTION 'Assignment request UID helper disagrees with auth.uid';
  END IF;
  INSERT INTO public.projects(id, name) VALUES (project_id, 'Assignment acceptance test');
  INSERT INTO public.project_members(project_id, user_id, role)
  VALUES (project_id, admin_id, 'admin');
  IF NOT public.is_admin(project_id) THEN
    RAISE EXCEPTION 'Hardened is_admin rejected project admin';
  END IF;

  FOREACH case_kind IN ARRAY ARRAY['plain', 'required', 'declined', 'volunteer'] LOOP
    person_id := gen_random_uuid();
    person_email := person_id || '@example.invalid';
    INSERT INTO auth.users(id, email, email_confirmed_at)
    VALUES (person_id, person_email, now());
    INSERT INTO public.project_invitations(project_id, invited_email, invited_by)
    VALUES (project_id, person_email, admin_id)
    RETURNING id INTO invitation_id;
    INSERT INTO invitation_cases(kind, user_id, email, invitation_id)
    VALUES (case_kind, person_id, person_email, invitation_id);
  END LOOP;

  INSERT INTO public.tasks(project_id, title, pending_assignee_ids)
  VALUES (project_id, 'Selected task',
    ARRAY[(SELECT user_id FROM invitation_cases WHERE kind = 'required')]);
  INSERT INTO public.tasks(project_id, title)
  VALUES (project_id, 'Other task');
  PERFORM set_config('test.project_id', project_id::text, true);
  PERFORM set_config('test.admin_id', admin_id::text, true);
END $$;

-- Exercise the RPC with the same database role used by a signed-in client.
SET LOCAL ROLE authenticated;
DO $$
DECLARE item invitation_cases%ROWTYPE;
BEGIN
  FOR item IN SELECT * FROM invitation_cases LOOP
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', item.user_id, 'email', item.email)::text, true);
    PERFORM public.respond_invitation(item.invitation_id, item.kind <> 'declined');
  END LOOP;
END $$;
RESET ROLE;

DO $$
DECLARE v_project_id uuid := current_setting('test.project_id')::uuid;
BEGIN
  IF EXISTS (
    SELECT 1 FROM invitation_cases c
    JOIN public.project_invitations i ON i.id = c.invitation_id
    WHERE i.status <> CASE WHEN c.kind = 'declined' THEN 'declined' ELSE 'accepted' END
  ) THEN RAISE EXCEPTION 'Wrong invitation status'; END IF;
  IF EXISTS (
    SELECT 1 FROM invitation_cases c
    LEFT JOIN public.project_members m
      ON m.project_id = v_project_id AND m.user_id = c.user_id
    WHERE (c.kind = 'declined' AND m.user_id IS NOT NULL)
       OR (c.kind <> 'declined' AND m.user_id IS NULL)
  ) THEN RAISE EXCEPTION 'Wrong project membership'; END IF;
  IF (SELECT count(*) FROM public.task_assignees a
      WHERE a.project_id = v_project_id) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.task_assignees a
       JOIN public.tasks t ON t.id = a.task_id
       JOIN invitation_cases c ON c.user_id = a.user_id
       WHERE t.title = 'Selected task' AND c.kind = 'required'
         AND a.is_required
     ) THEN RAISE EXCEPTION 'Required assignment missing or extra assignment created'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.tasks t
    JOIN invitation_cases c ON c.kind = 'required'
    WHERE t.project_id = v_project_id AND c.user_id = ANY(t.pending_assignee_ids)
  ) THEN RAISE EXCEPTION 'Pending assignment was not cleared'; END IF;
END $$;

-- The successful Accept path inserted a required assignee and cleared pending.
-- The helper must match the task, project, required flag, and request actor.
DO $$
DECLARE
  v_project_id uuid := current_setting('test.project_id')::uuid;
  v_selected_id uuid;
  v_other_id uuid;
  v_required invitation_cases%ROWTYPE;
  v_volunteer invitation_cases%ROWTYPE;
BEGIN
  SELECT id INTO STRICT v_selected_id FROM public.tasks
  WHERE project_id = v_project_id AND title = 'Selected task';
  SELECT id INTO STRICT v_other_id FROM public.tasks
  WHERE project_id = v_project_id AND title = 'Other task';
  SELECT * INTO STRICT v_required FROM invitation_cases WHERE kind = 'required';
  SELECT * INTO STRICT v_volunteer FROM invitation_cases WHERE kind = 'volunteer';
  PERFORM set_config('test.selected_task_id', v_selected_id::text, true);
  PERFORM set_config('test.other_task_id', v_other_id::text, true);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_required.user_id, 'email', v_required.email)::text, true);
  IF NOT public.assignment_executor_can_read_task_after_assignment(v_selected_id, v_project_id)
     OR public.assignment_executor_can_read_task_after_assignment(v_other_id, v_project_id)
     OR public.assignment_executor_can_read_task_after_assignment(v_selected_id, gen_random_uuid())
  THEN RAISE EXCEPTION 'Required assignee helper scope is wrong'; END IF;

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_volunteer.user_id, 'email', v_volunteer.email)::text, true);
  IF public.assignment_executor_can_read_task_after_assignment(v_selected_id, v_project_id)
     OR public.assignment_executor_can_read_task_after_assignment(v_other_id, v_project_id)
  THEN RAISE EXCEPTION 'Helper accepted a non-required user'; END IF;

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', current_setting('test.admin_id')::uuid)::text, true);
  IF NOT public.assignment_executor_can_read_task_after_assignment(v_selected_id, v_project_id)
     OR public.assignment_executor_can_read_task_after_assignment(v_other_id, v_project_id)
  THEN RAISE EXCEPTION 'Admin helper scope is wrong'; END IF;

  PERFORM set_config('request.jwt.claims', '{}', true);
  IF public.assignment_executor_can_read_task_after_assignment(v_selected_id, v_project_id)
  THEN RAISE EXCEPTION 'Helper accepted an anonymous request'; END IF;

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_required.user_id, 'email', v_required.email)::text, true);
END $$;
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN
    PERFORM public.assignment_executor_can_read_task_after_assignment(
      current_setting('test.selected_task_id')::uuid,
      current_setting('test.project_id')::uuid);
    RAISE EXCEPTION 'Authenticated user executed executor-only helper';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;
RESET ROLE;

-- Admin actor differs from the target in both approval and direct add paths.
DO $$
DECLARE
  v_project_id uuid := current_setting('test.project_id')::uuid;
  v_admin_id uuid := current_setting('test.admin_id')::uuid;
  v_approved_id uuid := gen_random_uuid();
  v_direct_id uuid := gen_random_uuid();
  v_request_id uuid;
BEGIN
  INSERT INTO auth.users(id, email, email_confirmed_at)
  VALUES (v_approved_id, v_approved_id || '@example.invalid', now()),
         (v_direct_id, v_direct_id || '@example.invalid', now());
  INSERT INTO public.join_requests(project_id, user_id)
  VALUES (v_project_id, v_approved_id) RETURNING id INTO v_request_id;
  PERFORM set_config('test.approved_id', v_approved_id::text, true);
  PERFORM set_config('test.direct_id', v_direct_id::text, true);
  PERFORM set_config('test.approve_request_id', v_request_id::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin_id,
      'email', v_admin_id || '@example.invalid')::text, true);
END $$;

SET LOCAL ROLE authenticated;
INSERT INTO public.tasks(project_id, title, pending_assignee_ids)
VALUES (current_setting('test.project_id')::uuid, 'Approved target task',
        ARRAY[current_setting('test.approved_id')::uuid]),
       (current_setting('test.project_id')::uuid, 'Direct target task',
        ARRAY[current_setting('test.direct_id')::uuid]);
SELECT public.approve_join_request(current_setting('test.approve_request_id')::uuid);
INSERT INTO public.project_members(project_id, user_id, role)
VALUES (current_setting('test.project_id')::uuid,
        current_setting('test.direct_id')::uuid, 'member');
RESET ROLE;

DO $$
DECLARE
  v_project_id uuid := current_setting('test.project_id')::uuid;
  v_approved_id uuid := current_setting('test.approved_id')::uuid;
  v_direct_id uuid := current_setting('test.direct_id')::uuid;
BEGIN
  IF (SELECT status FROM public.join_requests
      WHERE id = current_setting('test.approve_request_id')::uuid) <> 'approved'
     OR NOT EXISTS (SELECT 1 FROM public.project_members
                    WHERE project_id = v_project_id AND user_id = v_approved_id)
     OR NOT EXISTS (SELECT 1 FROM public.project_members
                    WHERE project_id = v_project_id AND user_id = v_direct_id)
  THEN RAISE EXCEPTION 'Admin member insertion path failed'; END IF;
  IF (SELECT count(*) FROM public.task_assignees a
      WHERE a.project_id = v_project_id AND a.user_id IN (v_approved_id, v_direct_id)) <> 2
     OR EXISTS (SELECT 1 FROM public.task_assignees a
                WHERE a.project_id = v_project_id
                  AND a.user_id IN (v_approved_id, v_direct_id)
                  AND NOT a.is_required)
     OR EXISTS (SELECT 1 FROM public.task_assignees a
                JOIN public.tasks t ON t.id = a.task_id
                WHERE a.user_id = current_setting('test.admin_id')::uuid
                  AND t.title IN ('Approved target task', 'Direct target task'))
     OR EXISTS (SELECT 1 FROM public.tasks t
                WHERE t.project_id = v_project_id
                  AND (v_approved_id = ANY(t.pending_assignee_ids)
                       OR v_direct_id = ANY(t.pending_assignee_ids)))
     OR NOT EXISTS (SELECT 1 FROM public.task_assignees a
                    JOIN public.tasks t ON t.id = a.task_id
                    WHERE a.user_id = v_approved_id AND t.title = 'Approved target task'
                      AND a.is_required)
     OR NOT EXISTS (SELECT 1 FROM public.task_assignees a
                    JOIN public.tasks t ON t.id = a.task_id
                    WHERE a.user_id = v_direct_id AND t.title = 'Direct target task'
                      AND a.is_required)
  THEN RAISE EXCEPTION 'Admin actor assigned the wrong target'; END IF;
END $$;

-- Create Project inserts initial members before creating its tasks. With no
-- pending selection, that path must not invent a required assignment.
SET LOCAL ROLE authenticated;
SELECT set_config('test.new_project_id',
  public.create_project_with_details(
    'Initial-member path', NULL, NULL::timestamptz,
    ARRAY[current_setting('test.direct_id')::uuid], ARRAY['Initial task'])::text,
  true);
RESET ROLE;
DO $$
DECLARE v_new_project uuid := current_setting('test.new_project_id')::uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.project_members
                 WHERE project_id = v_new_project
                   AND user_id = current_setting('test.direct_id')::uuid)
     OR (SELECT count(*) FROM public.tasks WHERE project_id = v_new_project) <> 1
     OR EXISTS (SELECT 1 FROM public.task_assignees
                WHERE project_id = v_new_project)
  THEN RAISE EXCEPTION 'Create Project produced an incorrect initial assignment'; END IF;
END $$;

-- Mirror ManageTaskScreen: create_project_with_details receives no initial
-- members or subtasks, then the client inserts the selected task and invites.
CREATE TEMP TABLE creation_cases (
  kind text PRIMARY KEY,
  user_id uuid NOT NULL,
  email text NOT NULL,
  invitation_id uuid
);
GRANT SELECT ON creation_cases TO authenticated;
DO $$
DECLARE v_kind text; v_user_id uuid;
BEGIN
  FOREACH v_kind IN ARRAY ARRAY['selected', 'unselected'] LOOP
    v_user_id := gen_random_uuid();
    INSERT INTO auth.users(id, email, email_confirmed_at)
    VALUES (v_user_id, v_user_id || '@example.invalid', now());
    INSERT INTO creation_cases(kind, user_id, email)
    VALUES (v_kind, v_user_id, v_user_id || '@example.invalid');
  END LOOP;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', current_setting('test.admin_id')::uuid,
      'email', current_setting('test.admin_id')::uuid || '@example.invalid')::text, true);
END $$;

SET LOCAL ROLE authenticated;
SELECT set_config('test.pending_project_id',
  public.create_project_with_details(
    'Pending assignment project', NULL, NULL::timestamptz,
    ARRAY[]::uuid[], ARRAY[]::text[])::text, true);
INSERT INTO public.tasks(project_id, title, pending_assignee_ids)
SELECT current_setting('test.pending_project_id')::uuid,
       'Subtask 1', ARRAY[c.user_id]
FROM creation_cases c WHERE c.kind = 'selected';
SELECT public.invite_by_email(current_setting('test.pending_project_id')::uuid, c.email)
FROM creation_cases c;
RESET ROLE;
UPDATE creation_cases c SET invitation_id = i.id
FROM public.project_invitations i
WHERE i.project_id = current_setting('test.pending_project_id')::uuid
  AND i.invited_email = c.email AND i.status = 'pending';

DO $$
DECLARE v_project_id uuid := current_setting('test.pending_project_id')::uuid;
BEGIN
  IF (SELECT count(*) FROM public.tasks
      WHERE project_id = v_project_id AND title = 'Subtask 1') <> 1
     OR EXISTS (SELECT 1 FROM public.project_members m
                JOIN creation_cases c ON c.user_id = m.user_id
                WHERE m.project_id = v_project_id)
     OR EXISTS (SELECT 1 FROM public.task_assignees
                WHERE project_id = v_project_id)
     OR NOT EXISTS (
       SELECT 1 FROM public.tasks t JOIN creation_cases c ON c.kind = 'selected'
       WHERE t.project_id = v_project_id AND c.user_id = ANY(t.pending_assignee_ids))
     OR EXISTS (
       SELECT 1 FROM public.tasks t JOIN creation_cases c ON c.kind = 'unselected'
       WHERE t.project_id = v_project_id AND c.user_id = ANY(t.pending_assignee_ids))
  THEN RAISE EXCEPTION 'Create Project pending fixture was not saved before joining'; END IF;
END $$;

SET LOCAL ROLE authenticated;
DO $$
DECLARE v_case creation_cases%ROWTYPE;
BEGIN
  FOR v_case IN SELECT * FROM creation_cases ORDER BY kind LOOP
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', v_case.user_id, 'email', v_case.email)::text, true);
    IF v_case.invitation_id IS NULL THEN
      RAISE EXCEPTION 'Create Project invitation was not found';
    END IF;
    PERFORM public.respond_invitation(v_case.invitation_id, true);
  END LOOP;
END $$;
RESET ROLE;

DO $$
DECLARE v_project_id uuid := current_setting('test.pending_project_id')::uuid;
BEGIN
  IF (SELECT count(*) FROM public.project_members m
      JOIN creation_cases c ON c.user_id = m.user_id
      WHERE m.project_id = v_project_id AND m.role = 'member') <> 2
     OR (SELECT count(*) FROM public.project_invitations i
         JOIN creation_cases c ON c.invitation_id = i.id
         WHERE i.project_id = v_project_id AND i.status = 'accepted') <> 2
     OR (SELECT count(*) FROM public.task_assignees
         WHERE project_id = v_project_id) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.task_assignees a
       JOIN creation_cases c ON c.user_id = a.user_id AND c.kind = 'selected'
       JOIN public.tasks t ON t.id = a.task_id AND t.title = 'Subtask 1'
       WHERE a.project_id = v_project_id AND a.is_required)
     OR EXISTS (
       SELECT 1 FROM public.task_assignees a
       JOIN creation_cases c ON c.user_id = a.user_id AND c.kind = 'unselected'
       WHERE a.project_id = v_project_id)
     OR EXISTS (
       SELECT 1 FROM public.tasks t
       JOIN creation_cases c ON c.kind = 'selected'
       WHERE t.project_id = v_project_id AND c.user_id = ANY(t.pending_assignee_ids))
  THEN RAISE EXCEPTION 'Create Project pending assignment did not resolve correctly'; END IF;
END $$;

-- Exercise the member INSERT policy and verify that neither voluntary join nor
-- a direct task edit can change a required assignment or protected task data.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', user_id, 'email', email)::text, true)
FROM invitation_cases WHERE kind = 'volunteer';
-- This temp table is only a shadowing probe. The admin fixture above and all
-- membership assertions use public.project_members explicitly.
CREATE TEMP TABLE project_members(project_id uuid, user_id uuid, role text);
INSERT INTO pg_temp.project_members(project_id, user_id, role)
VALUES (current_setting('test.project_id')::uuid, auth.uid(), 'admin');
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.project_members
    WHERE project_id = current_setting('test.project_id')::uuid
      AND user_id = current_setting('test.admin_id')::uuid AND role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Public admin fixture is missing';
  END IF;
  IF public.is_admin(current_setting('test.project_id')::uuid) THEN
    RAISE EXCEPTION 'is_admin followed a shadow project_members table';
  END IF;
END $$;
DROP TABLE pg_temp.project_members;
SET LOCAL ROLE authenticated;

DO $$
BEGIN
  IF public.assignment_request_uid() IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Member request UID helper disagrees with auth.uid';
  END IF;
  IF public.is_admin(current_setting('test.project_id')::uuid) THEN
    RAISE EXCEPTION 'Hardened is_admin accepted a project member';
  END IF;
  BEGIN
    EXECUTE 'SET ROLE tracktify_assignment_executor';
    RAISE EXCEPTION 'Member assumed assignment executor role';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;

INSERT INTO public.task_assignees(task_id, project_id, user_id, is_required)
SELECT t.id, t.project_id, auth.uid(), false
FROM public.tasks t
WHERE t.project_id = current_setting('test.project_id')::uuid
  AND t.title = 'Other task';

DO $$
DECLARE affected integer;
BEGIN
  BEGIN
    INSERT INTO public.task_assignees(task_id, project_id, user_id, is_required)
    SELECT t.id, t.project_id, auth.uid(), false
    FROM public.tasks t
    WHERE t.project_id = current_setting('test.project_id')::uuid
      AND t.title = 'Other task';
    RAISE EXCEPTION 'Duplicate voluntary assignment unexpectedly succeeded';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  UPDATE public.task_assignees SET is_required = true
  WHERE user_id = auth.uid()
    AND project_id = current_setting('test.project_id')::uuid;
  GET DIAGNOSTICS affected = ROW_COUNT;
  IF affected <> 0 THEN
    RAISE EXCEPTION 'Member promoted own assignment';
  END IF;
  BEGIN
    UPDATE public.tasks SET title = 'Unauthorized change'
    WHERE project_id = current_setting('test.project_id')::uuid
      AND title = 'Other task';
    RAISE EXCEPTION 'Protected task edit unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'HANYA_ADMIN' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE public.tasks SET due_date = now() + interval '1 day'
    WHERE project_id = current_setting('test.project_id')::uuid
      AND title = 'Other task';
    RAISE EXCEPTION 'Protected deadline edit unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'HANYA_ADMIN' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE public.tasks SET pending_assignee_ids = ARRAY[auth.uid()]
    WHERE project_id = current_setting('test.project_id')::uuid
      AND title = 'Other task';
    RAISE EXCEPTION 'Direct pending-list edit unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'HANYA_ADMIN' THEN RAISE; END IF;
  END;
END $$;

RESET ROLE;

DO $$
DECLARE v_project_id uuid := current_setting('test.project_id')::uuid;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.task_assignees a
    JOIN invitation_cases c ON c.user_id = a.user_id AND c.kind = 'volunteer'
    JOIN public.tasks t ON t.id = a.task_id AND t.title = 'Other task'
    WHERE a.project_id = v_project_id AND NOT a.is_required
  ) THEN RAISE EXCEPTION 'Voluntary assignment missing'; END IF;
END $$;

-- Promote through the authenticated admin's policy, not postgres privileges.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', current_setting('test.admin_id')::uuid,
    'email', current_setting('test.admin_id')::uuid || '@example.invalid')::text, true);
SET LOCAL ROLE authenticated;
INSERT INTO public.task_assignees(task_id, project_id, user_id, is_required)
SELECT t.id, t.project_id, c.user_id, true
FROM public.tasks t CROSS JOIN invitation_cases c
WHERE t.project_id = current_setting('test.project_id')::uuid
  AND t.title = 'Other task' AND c.kind = 'volunteer'
ON CONFLICT (task_id, user_id) DO UPDATE SET is_required = true;
RESET ROLE;

DO $$
DECLARE v_project_id uuid := current_setting('test.project_id')::uuid;
BEGIN
  IF (SELECT count(*) FROM public.task_assignees a
      JOIN invitation_cases c ON c.user_id = a.user_id AND c.kind = 'volunteer'
      WHERE a.project_id = v_project_id) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.task_assignees a
       JOIN invitation_cases c ON c.user_id = a.user_id AND c.kind = 'volunteer'
       WHERE a.project_id = v_project_id AND a.is_required
     ) THEN RAISE EXCEPTION 'Voluntary promotion did not preserve one row'; END IF;
END $$;

-- Even after a required assignment exists, a member cannot remove any
-- pending ID or change another task column with it.
DO $$
DECLARE
  v_project_id uuid := current_setting('test.project_id')::uuid;
  v_volunteer invitation_cases%ROWTYPE;
  v_required invitation_cases%ROWTYPE;
BEGIN
  SELECT * INTO v_volunteer FROM invitation_cases WHERE kind = 'volunteer';
  SELECT * INTO v_required FROM invitation_cases WHERE kind = 'required';
  UPDATE public.tasks
  SET pending_assignee_ids = ARRAY[v_volunteer.user_id, v_required.user_id]
  WHERE project_id = v_project_id AND title = 'Other task';
  PERFORM set_config('test.other_pending_id', v_required.user_id::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_volunteer.user_id, 'email', v_volunteer.email)::text, true);
END $$;

SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN
    UPDATE public.tasks
    SET pending_assignee_ids = array_remove(pending_assignee_ids, auth.uid())
    WHERE project_id = current_setting('test.project_id')::uuid
      AND title = 'Other task';
    RAISE EXCEPTION 'Member removed own pending ID';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'HANYA_ADMIN' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE public.tasks
    SET pending_assignee_ids = array_remove(
      pending_assignee_ids, current_setting('test.other_pending_id')::uuid)
    WHERE project_id = current_setting('test.project_id')::uuid
      AND title = 'Other task';
    RAISE EXCEPTION 'Member removed another user pending ID';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'HANYA_ADMIN' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE public.tasks
    SET title = 'Unauthorized combined edit',
        pending_assignee_ids = array_remove(pending_assignee_ids, auth.uid())
    WHERE project_id = current_setting('test.project_id')::uuid
      AND title = 'Other task';
    RAISE EXCEPTION 'Member changed a task column with pending ID';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'HANYA_ADMIN' THEN RAISE; END IF;
  END;
END $$;
RESET ROLE;

-- A downstream assignment error must roll back both the membership and the
-- invitation status. The test-only trigger forces that error.
CREATE FUNCTION public.test_reject_required_assignee() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.user_id = current_setting('test.fail_id')::uuid THEN
    RAISE EXCEPTION 'TEST_ASSIGNMENT_FAILURE';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER reject_required_assignee
BEFORE INSERT ON public.task_assignees
FOR EACH ROW EXECUTE FUNCTION public.test_reject_required_assignee();

DO $$
DECLARE
  v_project_id uuid := current_setting('test.project_id')::uuid;
  person_id uuid := gen_random_uuid();
  person_email text := person_id || '@example.invalid';
  invitation_id uuid;
  v_task_id uuid;
BEGIN
  INSERT INTO auth.users(id, email, email_confirmed_at)
  VALUES (person_id, person_email, now());
  INSERT INTO public.tasks(project_id, title, pending_assignee_ids)
  VALUES (v_project_id, 'Failure task', ARRAY[person_id])
  RETURNING id INTO v_task_id;
  INSERT INTO public.project_invitations(project_id, invited_email)
  VALUES (v_project_id, person_email) RETURNING id INTO invitation_id;
  PERFORM set_config('test.fail_id', person_id::text, true);
  PERFORM set_config('test.fail_invitation_id', invitation_id::text, true);
  PERFORM set_config('test.fail_task_id', v_task_id::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', person_id, 'email', person_email)::text, true);
END $$;

SET LOCAL ROLE authenticated;
DO $$
BEGIN
  IF public.assignment_request_uid() IS DISTINCT FROM
     current_setting('test.fail_id')::uuid THEN
    RAISE EXCEPTION 'Rollback A used the wrong authenticated user';
  END IF;
  BEGIN
    PERFORM public.respond_invitation(current_setting('test.fail_invitation_id')::uuid, true);
    RAISE EXCEPTION 'Accept unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'TEST_ASSIGNMENT_FAILURE' THEN RAISE; END IF;
  END;
  PERFORM set_config('test.fail_caught', 'true', true);
END $$;
RESET ROLE;

DO $$
DECLARE
  v_project_id uuid := current_setting('test.project_id')::uuid;
  person_id uuid := current_setting('test.fail_id')::uuid;
  invitation_id uuid := current_setting('test.fail_invitation_id')::uuid;
  v_task_id uuid := current_setting('test.fail_task_id')::uuid;
BEGIN
  IF current_setting('test.fail_caught', true) IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Rollback A did not reach the expected failure';
  END IF;
  IF EXISTS (SELECT 1 FROM public.project_members m
             WHERE m.project_id = v_project_id AND m.user_id = person_id)
     OR EXISTS (SELECT 1 FROM public.task_assignees
                WHERE task_id = v_task_id AND user_id = person_id)
     OR (SELECT status FROM public.project_invitations WHERE id = invitation_id) <> 'pending'
     OR NOT EXISTS (SELECT 1 FROM public.tasks
                    WHERE id = v_task_id AND person_id = ANY(pending_assignee_ids))
  THEN RAISE EXCEPTION 'Failed Accept left partial data'; END IF;
END $$;

DROP TRIGGER reject_required_assignee ON public.task_assignees;
DROP FUNCTION public.test_reject_required_assignee();

-- Failure after the guard clears pending must still roll back the
-- membership, required assignment, invitation status, and pending list.
CREATE FUNCTION public.test_fail_after_pending_clear() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF public.assignment_request_uid() = current_setting('test.fail_after_id')::uuid THEN
    IF NOT (current_setting('test.fail_after_id')::uuid = ANY(OLD.pending_assignee_ids))
       OR current_setting('test.fail_after_id')::uuid = ANY(NEW.pending_assignee_ids)
       OR NOT EXISTS (
         SELECT 1 FROM public.task_assignees a
         WHERE a.task_id = NEW.id AND a.project_id = NEW.project_id
           AND a.user_id = current_setting('test.fail_after_id')::uuid
           AND a.is_required
       ) THEN
      RAISE EXCEPTION 'TEST_AFTER_CLEAR_NOT_REACHED';
    END IF;
    RAISE EXCEPTION 'TEST_AFTER_CLEAR_FAILURE';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER zz_test_fail_after_pending_clear
AFTER UPDATE ON public.tasks
FOR EACH ROW EXECUTE FUNCTION public.test_fail_after_pending_clear();

DO $$
DECLARE
  v_project_id uuid := current_setting('test.project_id')::uuid;
  v_user_id uuid := gen_random_uuid();
  v_email text := v_user_id || '@example.invalid';
  v_invitation_id uuid;
  v_task_id uuid;
BEGIN
  INSERT INTO auth.users(id, email, email_confirmed_at)
  VALUES (v_user_id, v_email, now());
  INSERT INTO public.tasks(project_id, title, pending_assignee_ids)
  VALUES (v_project_id, 'After-clear failure task', ARRAY[v_user_id])
  RETURNING id INTO v_task_id;
  INSERT INTO public.project_invitations(project_id, invited_email)
  VALUES (v_project_id, v_email) RETURNING id INTO v_invitation_id;
  PERFORM set_config('test.fail_after_id', v_user_id::text, true);
  PERFORM set_config('test.fail_after_invitation_id', v_invitation_id::text, true);
  PERFORM set_config('test.fail_after_task_id', v_task_id::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_user_id, 'email', v_email)::text, true);
END $$;

SET LOCAL ROLE authenticated;
DO $$
BEGIN
  IF public.assignment_request_uid() IS DISTINCT FROM
     current_setting('test.fail_after_id')::uuid THEN
    RAISE EXCEPTION 'Rollback B used the wrong authenticated user';
  END IF;
  BEGIN
    PERFORM public.respond_invitation(
      current_setting('test.fail_after_invitation_id')::uuid, true);
    RAISE EXCEPTION 'After-clear failure unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'TEST_AFTER_CLEAR_FAILURE' THEN RAISE; END IF;
  END;
  PERFORM set_config('test.fail_after_caught', 'true', true);
END $$;
RESET ROLE;

DO $$
DECLARE
  v_project_id uuid := current_setting('test.project_id')::uuid;
  v_user_id uuid := current_setting('test.fail_after_id')::uuid;
  v_invitation_id uuid := current_setting('test.fail_after_invitation_id')::uuid;
  v_task_id uuid := current_setting('test.fail_after_task_id')::uuid;
BEGIN
  IF current_setting('test.fail_after_caught', true) IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Rollback B did not reach the expected failure';
  END IF;
  IF EXISTS (SELECT 1 FROM public.project_members
             WHERE project_id = v_project_id AND user_id = v_user_id)
     OR EXISTS (SELECT 1 FROM public.task_assignees
                WHERE task_id = v_task_id AND user_id = v_user_id)
     OR (SELECT status FROM public.project_invitations WHERE id = v_invitation_id) <> 'pending'
     OR NOT EXISTS (SELECT 1 FROM public.tasks
                    WHERE id = v_task_id AND v_user_id = ANY(pending_assignee_ids))
  THEN RAISE EXCEPTION 'After-clear failure left partial data'; END IF;
END $$;

DROP TRIGGER zz_test_fail_after_pending_clear ON public.tasks;
DROP FUNCTION public.test_fail_after_pending_clear();

-- A second postgres-owned trigger must not clear pending even when the
-- required assignment already exists.
CREATE FUNCTION public.test_unrelated_member_trigger() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  UPDATE public.tasks
  SET pending_assignee_ids = array_remove(pending_assignee_ids, auth.uid())
  WHERE project_id = NEW.project_id
    AND auth.uid() = ANY(pending_assignee_ids);
  RETURN NEW;
END;
$$;

CREATE TRIGGER zz_test_unrelated_member_trigger
AFTER INSERT ON public.project_members
FOR EACH ROW EXECUTE FUNCTION public.test_unrelated_member_trigger();

DO $$
DECLARE
  v_project_id uuid := current_setting('test.project_id')::uuid;
  v_volunteer invitation_cases%ROWTYPE;
  v_new_member uuid := gen_random_uuid();
BEGIN
  SELECT * INTO v_volunteer FROM invitation_cases WHERE kind = 'volunteer';
  UPDATE public.tasks
  SET pending_assignee_ids = ARRAY[v_volunteer.user_id]
  WHERE project_id = v_project_id AND title = 'Other task';
  INSERT INTO auth.users(id, email, email_confirmed_at)
  VALUES (v_new_member, v_new_member || '@example.invalid', now());
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_volunteer.user_id, 'email', v_volunteer.email)::text, true);

  BEGIN
    INSERT INTO public.project_members(project_id, user_id, role)
    VALUES (v_project_id, v_new_member, 'member');
    RAISE EXCEPTION 'Unrelated trigger cleared pending without assignment';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'HANYA_ADMIN' THEN RAISE; END IF;
  END;
END $$;

DROP TRIGGER zz_test_unrelated_member_trigger ON public.project_members;
DROP FUNCTION public.test_unrelated_member_trigger();

-- A disposable test-only membership lets us execute as the NOLOGIN role and
-- verify that unrelated writes fail at the column/table privilege boundary.
DO $$
DECLARE
  v_volunteer invitation_cases%ROWTYPE;
  v_required invitation_cases%ROWTYPE;
BEGIN
  SELECT * INTO STRICT v_volunteer FROM invitation_cases WHERE kind = 'volunteer';
  SELECT * INTO STRICT v_required FROM invitation_cases WHERE kind = 'required';
  PERFORM set_config('test.volunteer_claims',
    json_build_object('sub', v_volunteer.user_id, 'email', v_volunteer.email)::text, true);
  PERFORM set_config('test.required_claims',
    json_build_object('sub', v_required.user_id, 'email', v_required.email)::text, true);
  PERFORM set_config('test.required_id', v_required.user_id::text, true);
  PERFORM set_config('test.volunteer_id', v_volunteer.user_id::text, true);
END $$;
GRANT tracktify_assignment_executor TO postgres
  WITH SET TRUE, INHERIT FALSE GRANTED BY postgres;
DO $$
BEGIN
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
  THEN RAISE EXCEPTION 'Test membership grant affected Supabase grant'; END IF;
END $$;
SET ROLE tracktify_assignment_executor;
DO $$
BEGIN
  -- The required user's pending ID is gone, but SELECT must still see that
  -- task and no other task in the project.
  PERFORM set_config('request.jwt.claims', current_setting('test.required_claims'), true);
  IF (SELECT count(*) FROM public.tasks
      WHERE project_id = current_setting('test.project_id')::uuid) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.tasks
       WHERE id = current_setting('test.selected_task_id')::uuid
         AND project_id = current_setting('test.project_id')::uuid
         AND NOT (current_setting('test.required_id')::uuid = ANY(pending_assignee_ids)))
  THEN RAISE EXCEPTION 'Executor cannot see only the assigned task after pending removal'; END IF;
  PERFORM set_config('request.jwt.claims', current_setting('test.volunteer_claims'), true);
END $$;
DO $$
DECLARE v_affected integer;
BEGIN
  IF (SELECT count(*) FROM public.tasks
      WHERE project_id = current_setting('test.project_id')::uuid) <> 1
     OR (SELECT count(*) FROM public.task_assignees
         WHERE project_id = current_setting('test.project_id')::uuid) <> 1 THEN
    RAISE EXCEPTION 'Executor RLS exposed unrelated project rows';
  END IF;
  BEGIN
    UPDATE public.tasks SET title = 'Executor unauthorized title edit'
    WHERE project_id = current_setting('test.project_id')::uuid;
    RAISE EXCEPTION 'Executor updated task title';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    DELETE FROM public.task_assignees
    WHERE project_id = current_setting('test.project_id')::uuid;
    RAISE EXCEPTION 'Executor deleted task assignment';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    INSERT INTO public.tasks(project_id, title)
    VALUES (current_setting('test.project_id')::uuid, 'Executor insert');
    RAISE EXCEPTION 'Executor inserted task';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  -- Reproduce the failing transition with executor privileges: the required
  -- assignment already exists, and UPDATE removes the final pending ID.
  UPDATE public.tasks
  SET pending_assignee_ids = pg_catalog.array_remove(
    pending_assignee_ids, current_setting('test.volunteer_id')::uuid)
  WHERE id = current_setting('test.other_task_id')::uuid
    AND project_id = current_setting('test.project_id')::uuid
    AND current_setting('test.volunteer_id')::uuid = ANY(pending_assignee_ids);
  GET DIAGNOSTICS v_affected = ROW_COUNT;
  IF v_affected <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.tasks
       WHERE id = current_setting('test.other_task_id')::uuid
         AND NOT (current_setting('test.volunteer_id')::uuid = ANY(pending_assignee_ids)))
     OR (SELECT count(*) FROM public.tasks
         WHERE project_id = current_setting('test.project_id')::uuid) <> 1
  THEN RAISE EXCEPTION 'Executor could not finish pending removal safely'; END IF;
END $$;
RESET ROLE;
REVOKE tracktify_assignment_executor FROM postgres GRANTED BY postgres;
DO $$
BEGIN
  IF (SELECT count(*) FROM pg_catalog.pg_auth_members m
      WHERE m.roleid = 'tracktify_assignment_executor'::pg_catalog.regrole) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_auth_members m
       WHERE m.roleid = 'tracktify_assignment_executor'::pg_catalog.regrole
         AND m.member = 'postgres'::pg_catalog.regrole
         AND m.grantor = pg_catalog.to_regrole('supabase_admin')
         AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)
  THEN RAISE EXCEPTION 'Test membership revoke damaged Supabase grant'; END IF;
END $$;

ROLLBACK;
