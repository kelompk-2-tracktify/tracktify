# Push Android Tracktify

Proyek Firebase tujuan adalah `tracktify-f0b5f`, nomor proyek `593980168912`, untuk aplikasi Android `com.tracktify.tracktify`. Supabase Auth menentukan pemilik perangkat. Supabase menyimpan isi inbox dan Realtime memperbarui layar. Android menampilkan pesan sistem sesuai tipe kejadian ketika aplikasi di background atau terminated.

## 1. Siapkan pengirim Firebase

1. Di Google Cloud Console pilih proyek `tracktify-f0b5f`, buka **APIs & Services → Library**, lalu aktifkan **Firebase Cloud Messaging API**. Periksa status HTTP v1 di Firebase Console → Project settings → Cloud Messaging.
2. Di **IAM & Admin → Service Accounts**, buat atau pilih akun khusus pengirim. Berikan akses pada proyek tujuan dengan izin `cloudmessaging.messages.create`. Peran bawaan **Firebase Cloud Messaging API Admin** menyediakan izin ini. Peran khusus dapat membatasi izin lebih lanjut.
3. Pada akun tersebut buka **Keys → Add key → Create new key → JSON**. Transfer JSON melalui saluran administrasi privat langsung ke secret pada langkah berikut, lalu hapus salinan unduhan sementara sesuai prosedur tim. Simpan private key operasional hanya di Supabase Functions Secrets. Jangan menempelkannya ke chat, source code, SQL, terminal history, log, atau aset Flutter. File konfigurasi Android yang dibuat Firebase berbeda dari kredensial server.

## 2. Siapkan database dan secrets Supabase

1. Pilih proyek Supabase yang digunakan aplikasi. Di SQL Editor jalankan **sekali** file [push_devices.sql](push_devices.sql) sebagai administrator. Migration transaksional ini memerlukan `public.profiles.id` bertipe UUID. Tabel inbox, deadline, dan jadwal yang sudah ada tetap digunakan.
2. Di **Edge Functions → Secrets**, tambahkan `FIREBASE_SERVICE_ACCOUNT_JSON` dengan nilai JSON lengkap dari langkah 1. Pastikan newline di nilai JSON `private_key` tetap valid saat diparse sebagai JSON.
3. Buat secret acak sedikitnya 32 byte dengan password manager. Simpan sebagai `TRACKTIFY_WEBHOOK_SECRET` di Functions Secrets. Salin nilai yang sama secara privat ke konfigurasi header webhook pada langkah 4. Saat rotasi, perbarui kedua sisi secara terkoordinasi.
4. Pastikan runtime hosted menyediakan `SUPABASE_URL` dan `SUPABASE_SERVICE_ROLE_KEY`. Keduanya dibaca dari environment server. Flutter memakai sesi pengguna dan RPC terautentikasi. Jangan memakai service role sebagai header webhook.

## 3. Deploy send-push

Dari root checkout, gunakan Supabase CLI yang sudah diautentikasi untuk proyek tujuan. Ambil project reference aktual dari Supabase Dashboard. Konfirmasi lingkungan yang dipilih sebelum deployment.

```sh
supabase functions deploy send-push --project-ref <PROJECT_REF> --no-verify-jwt
```

[config.toml](config.toml) menonaktifkan pemeriksaan JWT gateway khusus untuk `send-push`. Handler memeriksa header rahasia sebelum membaca payload atau mengakses database. Di dashboard pastikan fungsi sudah tersedia, secrets sudah terisi, dan POST tanpa header menghasilkan HTTP 401. Jika konfigurasi gateway meminta JWT untuk fungsi ini, selaraskan pengaturan per fungsi dengan file konfigurasi.

## 4. Aktifkan Database Webhook

Setelah fungsi dan autentikasinya terverifikasi, buka **Database → Webhooks**. Periksa webhook yang sudah ada, lalu buat satu webhook dengan konfigurasi berikut.

| Pengaturan | Nilai |
|---|---|
| Name | `tracktify-notification-push` |
| Schema dan table | `public.notifications` |
| Events | Centang **INSERT** saja |
| Destination | Supabase Edge Function **send-push** di proyek yang sama |
| HTTP method | POST |
| Header Content-Type | `application/json` |
| Header x-tracktify-webhook-secret | Nilai privat yang sama dengan Functions Secret terkait |

Gunakan payload Database Webhook standar dengan `type`, `schema`, `table`, dan `record`. Function mengambil ID, penerima, dan tipe dari payload. Isi lengkap serta actor tidak diteruskan ke perangkat. Perubahan status baca atau penghapusan inbox tidak menimbulkan pengiriman.

## 5. Uji dan pantau

1. Uji lebih dahulu di lingkungan uji yang memiliki migration dan konfigurasi pengirim yang sesuai. Instal APK pada Android dengan Google Play services, buka aplikasi, login dengan Supabase, lalu buka inbox dan pilih **Aktifkan Notifikasi**. Periksa izin sistem dan status sinkronisasi. Melalui dashboard, periksa jumlah registrasi tanpa mengekspor FID:

```sql
select platform, count(*) as devices, max(last_seen_at) as latest_sync
from public.push_devices group by platform;
```

2. Gunakan akun kedua untuk menghasilkan aktivitas yang memang membuat satu notifikasi bagi akun penguji, misalnya undangan. Di foreground pastikan inbox dan badge berubah sekali melalui Realtime serta status baca tetap sama. Download atau tampilkan isi lengkap hanya melalui inbox yang dilindungi RLS.
3. Ulangi dengan aplikasi di background, lalu dengan proses dihentikan secara normal. Periksa tray Android: untuk undangan, judul **Undangan proyek** dan isi **Ada undangan proyek untukmu.** Untuk tipe lain cocokkan dengan pemetaan di handler. Ketukan membuka inbox, dan Back kembali ke halaman sebelumnya. Buka aplikasi minimal sekali setelah instalasi. Setelah **Force stop** dari Settings, Android memerlukan aplikasi dibuka kembali.
4. Uji dua perangkat dalam satu akun, rotasi FID, logout online, login akun lain pada HP yang sama, dan logout saat offline. Saat offline pencabutan di server dapat tertunda. Pesan tetap per tipe membatasi paparan nama dan isi proyek, dan sinkronisasi berikutnya dengan bukti instalasi yang sama memperbarui kepemilikan. Inbox selalu mengikuti sesi Supabase aktif.
5. Periksa **Edge Functions → send-push → Invocations / Logs** dan riwayat Database Webhook. Ringkasan berisi `sent`, `skipped`, `invalid`, `failed` dan kode hasil. `sent` berarti FCM menerima request; tampilan di sistem juga dipengaruhi izin, konektivitas, dan pengaturan perangkat. Batasi akses admin ke riwayat webhook karena payload database dapat berisi isi inbox.

## Pengiriman berulang dan pemulihan

Function mengklaim pasangan ID notifikasi dan ID perangkat secara atomik. Perangkat yang sudah sukses dilewati saat event diputar ulang. Klaim aktif berlangsung dua menit. Kegagalan sebagian memberikan 503 agar pemanggil dapat mencoba lagi; tidak ada asumsi bahwa Database Webhook otomatis mengulang request gagal. Pantau kegagalan dan jalankan ulang event INSERT asli melalui alat admin yang terautentikasi dan header privat. Jangan membuat baris inbox baru untuk retry. Untuk 429/503, gunakan jeda yang meningkat dengan jitter dan hormati Retry-After FCM jika tersedia. Setelah timeout saat worker masih hidup, tunggu klaim kedaluwarsa.

Model retry bersifat *at-least-once* untuk event yang dikirim ulang. Jika FCM menerima pesan tepat sebelum worker kehilangan hasil atau gagal menyimpan status, retry dapat mengirim lagi. Tag notifikasi Android memakai ID inbox agar percobaan ulang menargetkan entri tray yang sama. Riwayat klaim privat perlu dipertahankan sepanjang jendela replay yang digunakan tim.

| Gejala | Pemeriksaan dan tindakan |
|---|---|
| HTTP 401 dari fungsi | Periksa konfigurasi JWT per fungsi, nama header dan kecocokan Functions Secret. |
| HTTP 400 dari fungsi | Periksa schema, table, event INSERT, UUID notifikasi/penerima dan tipe notifikasi. |
| `oauth`, FCM 401/403 | Periksa JSON akun layanan, validitas key, waktu sistem, IAM, API aktif, serta Firebase project tujuan. Cocokkan Firebase project aplikasi dan pengirim. |
| `database` | Periksa migration selesai, grant RPC, dan environment Supabase server. |
| FCM 400 | Periksa payload HTTP v1 dan format FID. Handler menghapus registrasi hanya pada detail FCM `UNREGISTERED`, dengan filter pemilik, FID, dan versi registrasi. |
| Tidak ada perangkat, atau pesan tidak tampil | Periksa izin Android, jaringan, metadata FID pada merged manifest, waktu sinkronisasi perangkat, status force-stop, dan Google Play services. |

Pengujian lokal Edge dapat dijalankan dengan `deno check supabase/functions/send-push/index.ts` dan `node --test supabase/functions/send-push/handler_test.mjs` (Node dengan dukungan TypeScript bawaan). Tes Flutter memakai `flutter test --no-pub`.

Referensi: [registrasi FID Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/client), [target HTTP v1](https://firebase.google.com/docs/reference/fcm/rest/v1/projects.messages), [otorisasi pengirim](https://firebase.google.com/docs/cloud-messaging/send/v1-api), [Database Webhooks](https://supabase.com/docs/guides/database-webhooks).
