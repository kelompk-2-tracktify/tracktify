# Penerapan notifikasi Tracktify

Jalankan pemeriksaan berikut di SQL Editor sebagai administrator. Checkout berisi baseline inbox dan push yang sudah diterapkan. Definisi scanner dan job lama di produksi harus diperiksa pada database tujuan.

```sql
select n.nspname, p.oid::regprocedure as signature, p.prorettype::regtype as result,
       p.proowner::regrole as owner, p.proacl, pg_get_functiondef(p.oid)
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where p.proname='scan_deadline_reminders';
select extname from pg_extension where extname='pg_cron';
-- Setelah memastikan pg_cron tersedia. Periksa command job terkait secara privat di Dashboard.
select jobid, jobname, schedule, active, database, username,
       command ilike '%scan_deadline_reminders%' as calls_scanner
from cron.job order by jobid;
select schemaname,tablename from pg_tables where tablename ~ '(remind|deliver)';
select type,count(*),count(dedupe_key) as keyed from public.notifications
where type like 'deadline%' group by type;
select event_object_table,trigger_name,event_manipulation,action_timing
from information_schema.triggers where trigger_schema='public' and trigger_name like 'notification_%';
select policyname,cmd,roles from pg_policies where schemaname='public' and tablename='notifications';
```

1. Tinjau penerima, fungsi pembungkus yang dipanggil job, jadwal, format kunci pengiriman lama, serta hak akses khusus. Simpan definisi dan grant lama untuk pemulihan. Jika sudah ada sistem yang ekuivalen, pertahankan sistem tersebut. Jika implementasinya berbeda, petakan riwayat milestone lama ke `tracktify_notification_private.deliveries` sebelum cutover atau pilih waktu ketika tidak ada milestone lama yang tumpang tindih. Inbox yang pernah dihapus membutuhkan riwayat pengiriman lama untuk rekonsiliasi. Klaim push setelah upgrade melewati reminder lama yang tidak memiliki kunci baru. Selesaikan pengiriman yang masih relevan sebelum beralih.
2. Di staging dengan webhook keluar dimatikan, jalankan `notification_events_upgrade.sql` dan `deadline_notifications_upgrade.sql` melalui SQL Editor. Keduanya transaksional dan dapat dijalankan ulang. Fungsi scanner baru menggunakan signature `public.scan_deadline_reminders() returns void`. Jika scanner lama berbeda signature, schema, atau return type, sesuaikan upgrade dengan definisi aktual terlebih dahulu. Untuk signature yang sama, setelah peninjauan riwayat dan caller selesai, tambahkan `set local tracktify.reviewed_scanner = 'on';` tepat setelah `begin;` saat penerapan pertama. Pertahankan satu scanner. Pastikan hanya administrator tepercaya dan role job yang sesuai dapat mengeksekusinya.
3. Jalankan `tests/notification_events.sql` dan `tests/deadline_notifications.sql` di database uji terisolasi. Keduanya memakai RPC, trigger, dan tabel asli dalam transaksi yang di-rollback. Scanner membaca semua proyek aktif. Terapkan kedua upgrade di produksi hanya setelah review dan hasil staging sesuai.
4. Gunakan kembali job yang sudah aktif dan menunjuk scanner yang benar. Jendela pemindaian 15 menit mengakomodasi jitter untuk jadwal lima menit. Jika job lebih jarang atau sering terlambat melampaui jendela, tinjau penyesuaian job yang sama menggunakan Dashboard. Periksa role, database, dan job yang memanggil scanner melalui fungsi perantara. Setelah memastikan tidak ada jadwal ekuivalen, administrator dapat membuat job berikut **sekali** di database tujuan.

```sql
do $$
begin
  if not exists (select from cron.job where database=current_database()
    and (jobname='tracktify-deadline-reminders' or command ilike '%scan_deadline_reminders%')) then
    perform cron.schedule('tracktify-deadline-reminders','*/5 * * * *',
      'select public.scan_deadline_reminders()');
  end if;
end $$;
```

Periksa satu job aktif dan eksekusi sukses di Cron History pada dua interval berikutnya. Scanner mengambil deadline dan penerima terkini. Waktu absolut dan kunci per penerima, proyek/subtugas, timestamp deadline, dan ambang detik membedakan milestone mingguan. Kunci tetap ada setelah inbox dihapus. Keterlambatan melebihi 15 menit melewatkan milestone tersebut agar pengingat lama tidak terkirim. Riwayat inbox tetap menunjukkan event yang memang terjadi. Pemeriksaan kedua saat klaim push melewati reminder yang sudah bergeser, selesai, kedaluwarsa, atau kehilangan penerima. Perubahan sesudah klaim dan pesan yang sudah diterima FCM berada di luar transaksi PostgreSQL.
