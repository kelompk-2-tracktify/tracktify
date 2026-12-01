-- ============================================================
-- Tracktify - Security Hardening Migration
-- Tujuan:
-- 1. Mencabut privilege tabel yang tidak diperlukan.
-- 2. Memperbaiki default privileges schema public.
-- 3. Membatasi akses RPC lama untuk pengguna anonim.
-- 4. Mempertahankan akses authenticated.
--
-- Fungsi approve_join_request dikelola secara terpisah
-- melalui supabase/approve_join_request.sql.
--
-- Migration ini mendokumentasikan perubahan yang sudah
-- diterapkan dan diverifikasi di Supabase Production.
-- ============================================================

BEGIN;

-- ============================================================
-- 1. REVOKE PRIVILEGE TABEL
-- ============================================================

REVOKE MAINTAIN, REFERENCES, TRIGGER, TRUNCATE
ON TABLE
  public.profiles,
  public.projects,
  public.project_members,
  public.tasks,
  public.task_assignees,
  public.join_requests,
  public.project_invitations
FROM anon, authenticated;


-- ============================================================
-- 2. PERBAIKI DEFAULT PRIVILEGES
-- Untuk tabel baru yang dibuat oleh postgres di public.
-- ============================================================

ALTER DEFAULT PRIVILEGES
FOR ROLE postgres
IN SCHEMA public
REVOKE MAINTAIN, REFERENCES, TRIGGER, TRUNCATE
ON TABLES
FROM anon, authenticated;


-- ============================================================
-- 3. AMANKAN HELPER FUNCTION RLS
-- ============================================================

REVOKE EXECUTE
ON FUNCTION public.is_admin(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.is_admin(uuid)
TO authenticated;


REVOKE EXECUTE
ON FUNCTION public.is_member(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.is_member(uuid)
TO authenticated;


-- ============================================================
-- 4. AMANKAN RPC VERSI LAMA
-- Fungsi dipertahankan untuk kompatibilitas.
-- Hanya pengguna authenticated yang boleh menjalankannya.
-- ============================================================

REVOKE EXECUTE
ON FUNCTION public.send_join_request(text)
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.send_join_request(text)
TO authenticated;


REVOKE EXECUTE
ON FUNCTION public.my_join_requests()
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.my_join_requests()
TO authenticated;


REVOKE EXECUTE
ON FUNCTION public.my_invitations()
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.my_invitations()
TO authenticated;


REVOKE EXECUTE
ON FUNCTION public.accept_invitation(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.accept_invitation(uuid)
TO authenticated;


REVOKE EXECUTE
ON FUNCTION public.decline_invitation(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.decline_invitation(uuid)
TO authenticated;

COMMIT;