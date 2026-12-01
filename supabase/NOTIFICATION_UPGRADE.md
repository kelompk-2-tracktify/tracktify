# Revisi notifikasi untuk skema produksi

## Status penerapan

Produksi sudah memiliki job aktif `tracktify-deadline-reminders`, setiap lima menit (`*/5 * * * *`), dengan perintah `SELECT tracktify_notification_private.scan_deadline_reminders();`. Entry point menerima `p_now timestamptz` dan dapat dipanggil tanpa argumen oleh cron. Produksi juga memiliki `tracktify_notification_private.process_deadline_reminders(timestamptz)` dan `tracktify_notification_private.subtask_reminder_users(uuid, uuid)`.

Untuk tahap deadline, **tidak ada migration untuk diterapkan**. File `deadline_notifications_upgrade.sql` pada revisi ini hanya berisi komentar. Versi dari commit `fe1cf30` mengasumsikan scanner publik, kunci berbeda, dan jendela klaim 15 menit. Penggunaan versi itu tidak sesuai dengan job produksi. Jika sebuah lingkungan pernah menerapkan versi itu, inventarisasi fungsi dan pemanggil aktual sebelum merencanakan pemulihan di lingkungan tersebut. Revisi komentar ini tidak membalikkan DDL yang telah dijalankan. Upgrade undangan dalam `notification_events_upgrade.sql` merupakan perubahan terpisah.

## Kontrak yang dikonfirmasi

Scanner menangani empat tipe reminder untuk proyek dan subtugas. Reminder biasa memakai `project:<project_id>:<type>:<deadline_epoch>` atau `task:<task_id>:<type>:<deadline_epoch>`, masing-masing empat komponen. Reminder mingguan memakai `project:<project_id>:deadline_weekly:<deadline_epoch>:<days_before>` atau `task:<task_id>:deadline_weekly:<deadline_epoch>:<days_before>`, masing-masing lima komponen. `deadline_epoch` dihitung dengan `extract(epoch FROM due_date)::bigint`. Komponen `days_before` membedakan milestone 21, 14, dan 7 hari pada deadline yang sama. Riwayat dan baris inbox dengan kunci tersebut tetap dibutuhkan untuk deduplikasi serta replay. Baseline lokal memakai kunci unik per penerima dan menyimpan riwayat delivery secara terpisah dari inbox.

## Audit klaim dan hak fungsi

Dalam baseline `push_devices.sql`, `public.claim_push_delivery(uuid, uuid, uuid, text, uuid)` memeriksa pasangan perangkat/penerima dan mengambil lease. Fungsi ini menggunakan `SECURITY DEFINER`, `search_path = ''`, referensi tabel dengan schema eksplisit, serta grant EXECUTE untuk `service_role` setelah revoke dari PUBLIC dan role aplikasi. Fungsi ini sendiri belum memeriksa status objek atau timestamp deadline. Deduplikasi scanner mencegah insert ganda, tetapi tidak membatalkan webhook yang sudah antre setelah sumber berubah.

Untuk menyelesaikan validasi klaim, audit salinan definisi produksi scanner, processor, helper penerima, claim dan helper pembentuk key, termasuk owner, ACL efektif, default parameter, dan konfigurasi `search_path`. Pastikan pemilik adalah role tepercaya, scanner hanya dapat dipanggil role job yang berwenang, dan klaim hanya tersedia untuk pengirim server serta pemilik tepercaya. Owner, grant langsung dan keanggotaan role produksi belum terverifikasi dari checkout ini. Tidak ada perubahan ownership atau grant dalam revisi deadline.

Klaim yang sesuai harus mengecek sumber, status, deadline absolut, kunci asli dan penerima saat ini sebelum mengambil lease. Reminder yang telah diterbitkan tetap layak setelah jendela pemindaian selama sumber dan penerimanya masih valid. Pengiriman yang sudah diterima FCM berada di luar transaksi database.

## Pengujian yang disiapkan

`tests/deadline_notifications.sql` adalah tes penerimaan untuk salinan database produksi yang terisolasi, dengan webhook keluar dinonaktifkan. Tes memanggil scanner privat dengan jam uji dan memeriksa empat tipe, penerima, key biasa dan mingguan, milestone 21/14/7 hari dengan deadline yang sama, scan ulang, klaim reminder yang webhook-nya terlambat, serta deduplikasi push per perangkat. Tes ini belum dijalankan pada revisi lokal ini. Hasil PGlite sebelumnya berlaku hanya untuk scanner publik yang telah ditarik.

Validasi stale claim masih merupakan pekerjaan lanjutan. Skenario yang diperlukan mencakup perubahan deadline proyek dan subtugas, proyek completed, subtugas completed, deadline yang sudah lewat, serta penerima yang kehilangan keanggotaan atau penugasan. Baseline `claim_push_delivery` tidak mendukung penolakan skenario ini, sehingga tes penerimaan di atas tidak menyatakan skenario tersebut lulus. Revisi fungsi klaim memerlukan definisi scanner dan klaim produksi yang telah diverifikasi.
