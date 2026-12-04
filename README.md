# Tracktify

Aplikasi mobile manajemen tugas kelompok (Task Manager Kolaboratif) berbasis Flutter dan Supabase. Tracktify membantu kelompok membagi tugas secara adil, memantau progres tiap anggota, dan menyelesaikan proyek tepat waktu.

## Fitur

**Akun**
1. Sign Up dan Login dengan email dan password.
2. Login dengan Google.
3. Lupa password lewat kode OTP.
4. Sesi tersimpan, dan halaman yang butuh login dijaga oleh route guard.

**Task List**
1. Daftar project milik pengguna dengan progress ring dan jumlah subtugas selesai.
2. Pencarian berdasarkan judul project atau nama subtugas.
3. Filter status (All, In Progress, Completed, Cancelled) dan filter waktu (All Time, Today, This Week, This Month).
4. Tampilan kosong dengan pilihan Create New Task atau Join Project.

**Project dan subtugas**
1. Membuat dan mengubah project: judul, deskripsi, tenggat, anggota, dan subtugas.
2. Pembuat project otomatis menjadi Admin, dan kode undangan dibuat otomatis.
3. Progress dihitung otomatis dari subtugas berstatus selesai dibagi total subtugas.
4. Tampilan Admin: kelola subtugas, kelola anggota, proses permintaan bergabung, Edit, Delete All, Copy Code.
5. Tampilan Anggota: ubah status subtugas miliknya, lihat anggota, Leave Project.

**Bergabung ke project**
1. Join with Code: kirim permintaan dengan kode undangan, lengkap dengan status Pending dan Cancel Request.
2. Direct Invitations: undangan langsung dengan Accept dan Decline.
3. Admin memproses permintaan lewat Approve atau Decline.

**Profile**
1. Ubah nama lewat tombol Edit.
2. Ganti dan hapus foto profil (disimpan di Supabase Storage).
3. Status akun terhubung (Google dan Email).
4. Logout.

**Notifikasi**
1. Inbox notifikasi di dalam aplikasi, dengan badge belum dibaca di Task List yang diperbarui lewat Realtime.
2. Push notification lewat Firebase Cloud Messaging (FCM), tampil di tray Android saat aplikasi di background atau ditutup.
3. Tombol Aktifkan Notifikasi di inbox untuk meminta izin dan mendaftarkan perangkat.
4. Ketukan pada notifikasi membuka layar yang sesuai.
5. Pengingat tenggat otomatis untuk project dan subtugas (1 hari, 12 jam, 1 jam, dan mingguan).
6. Notifikasi aktivitas: undangan, undangan diterima, project atau subtugas dibuat, diubah, dihapus, selesai, serta anggota keluar atau dikeluarkan.

**Hak akses**
Aturan akses dijaga di database dengan Row Level Security, bukan hanya disembunyikan di tampilan. Anggota tidak dapat mengubah data milik orang lain, dan orang di luar project tidak dapat membaca isinya.

## Tech Stack

| Bagian            | Teknologi                                                    |
| ----------------- | ------------------------------------------------------------ |
| Aplikasi          | Flutter (Dart)                                               |
| State management  | Riverpod                                                     |
| Navigasi          | go_router                                                    |
| Backend           | Supabase (Auth, PostgreSQL, Storage, Realtime)               |
| Akses data        | supabase_flutter, fungsi database (RPC)                      |
| Push notification | Firebase Cloud Messaging (firebase_core, firebase_messaging) |
| Pengirim push     | Supabase Edge Function `send-push` dan Database Webhook      |
| Foto profil       | image_picker                                                 |
| Format tanggal    | intl                                                         |
| Desain            | Figma                                                        |

## Prasyarat

1. Flutter **3.50.1** (Dart **3.14.0**). Proyek mensyaratkan Dart minimal 3.13.7. Cek dengan `flutter --version`, dan usahakan seluruh anggota memakai versi yang sama.
2. Android Studio dengan plugin Flutter dan Dart, serta Android SDK.
3. Emulator Android (Device Manager) atau HP Android dengan USB debugging aktif.
4. Git dan akun GitHub yang sudah menjadi kolaborator repositori.
5. Akses ke project Supabase tim.
6. Untuk menguji notifikasi: emulator atau HP Android dengan **Google Play services**. Berkas `android/app/google-services.json` sudah ada di repositori untuk project Firebase tim.

## Menjalankan proyek

1. Clone repositori dan pindah ke branch `develop`:
   ```bash
   git clone https://github.com/kelompk-2-tracktify/tracktify.git
   cd tracktify
   git checkout develop
   ```
2. Ambil dependensi:
   ```bash
   flutter pub get
   ```
3. Pastikan `lib/core/supabase_config.dart` berisi URL project dan anon key. URL harus polos, tanpa tambahan path:
   ```
   https://<project-ref>.supabase.co
   ```
4. Jalankan emulator, lalu:
   ```bash
   flutter run
   ```
   Kalau build gagal karena versi Android Gradle Plugin, lihat bagian [Pemecahan masalah](#pemecahan-masalah).

## Menyiapkan Supabase

Database dipakai bersama oleh seluruh tim, jadi skrip SQL cukup dijalankan **satu kali** oleh satu orang, lewat SQL Editor di dashboard Supabase.

Urutan yang disarankan:

1. `supabase/schema.sql`: tabel, trigger pembuat profil otomatis, dan pengaktifan Realtime.
2. `supabase/rls.sql`: aturan akses (RLS) untuk semua tabel.
3. `supabase/create_project_with_details.sql`: fungsi pembuat project beserta anggota dan subtugas dalam satu transaksi.
4. `supabase/join_requests_rpc.sql`: fungsi untuk layar Join Task.
5. `supabase/profile_storage.sql`: bucket `avatars` dan aturan aksesnya untuk foto profil.
6. `supabase/rls_orang3.sql`: pembatasan ubah status subtugas.
7. `supabase/notifications.sql`: tabel inbox notifikasi beserta RLS dan trigger kejadian.
8. `supabase/push_devices.sql`: tabel perangkat penerima push dan fungsi klaim pengiriman.
9. `supabase/notification_events_upgrade.sql`: perubahan notifikasi undangan.

Skrip lain di folder `supabase/` (misalnya `join_rpc.sql`, `invite_by_email.sql`, `deadline_timestamps.sql`) mengikuti kebutuhan fiturnya. Tanyakan ke pemegang database sebelum menjalankannya. Penyiapan pengiriman push (Edge Function dan webhook) dijelaskan di bagian [Notifikasi dan Firebase](#notifikasi-dan-firebase).

Catatan penting:
1. Perubahan tabel selalu lewat file di folder `supabase/` dan diumumkan di grup.
2. Konfirmasi email sebaiknya dimatikan selama pengembangan (Authentication, Providers, Email).
3. Login dengan Google butuh konfigurasi OAuth di Google Cloud dan penyedia Google di Supabase. Untuk menautkan akun Google dari Profile, aktifkan juga opsi manual linking.
4. Pengiriman email bawaan Supabase dibatasi jumlahnya, jadi jangan terlalu sering menguji Sign Up dan Forgot Password.
5. Project Supabase gratis bisa dijeda bila lama tidak aktif. Aktifkan sebelum demo.

### Skema data

| Tabel                 | Isi                                                           |
| --------------------- | ------------------------------------------------------------- |
| `profiles`            | Nama, email, dan foto pengguna (id sama dengan id akun Auth)  |
| `projects`            | Nama, deskripsi, kode undangan unik, tenggat, status, pembuat |
| `project_members`     | Anggota project dengan peran `admin` atau `member`            |
| `tasks`               | Subtugas (status: todo, in_progress, completed, cancelled)    |
| `task_assignees`      | Penugasan subtugas ke anggota project                         |
| `join_requests`       | Permintaan bergabung (pending, approved, declined)            |
| `project_invitations` | Undangan langsung berdasarkan email                           |
| `notifications`       | Inbox notifikasi per pengguna (tipe, judul, isi, status baca) |
| `push_devices`        | Perangkat Android pengguna yang terdaftar untuk menerima push |

Progress project dihitung dari subtugas berstatus `completed` dibagi total subtugas, dan tidak disimpan di database.

## Notifikasi dan Firebase

Tracktify memakai dua jalur notifikasi yang saling melengkapi:

1. **Inbox di aplikasi.** Isi notifikasi disimpan di tabel `notifications` (Supabase) dan layar memperbaruinya lewat Realtime. Akses data dijaga RLS, jadi pengguna hanya bisa membaca, menandai baca, dan menghapus notifikasi miliknya.
2. **Push lewat Firebase Cloud Messaging.** Firebase hanya dipakai untuk mengantar pesan ke perangkat. Identitas pemilik perangkat tetap ditentukan oleh Supabase Auth.

Alurnya:

```
Kejadian di database (undangan, perubahan tugas, pengingat tenggat)
  -> baris baru di public.notifications
  -> Database Webhook (INSERT)
  -> Edge Function send-push
  -> FCM (HTTP v1)
  -> tray Android -> ketuk -> aplikasi membuka layar terkait
```

Isi lengkap notifikasi tidak dikirim ke perangkat. Edge Function hanya mengirim pesan tetap sesuai tipe kejadian, dan isi lengkapnya dibaca dari inbox yang dilindungi RLS.

### Konfigurasi sisi aplikasi

1. Paket `firebase_core` dan `firebase_messaging` ada di `pubspec.yaml`.
2. `android/app/google-services.json` dan `lib/firebase_options.dart` berisi konfigurasi klien untuk project Firebase `tracktify-f0b5f` dengan nama paket Android `com.tracktify.tracktify`. Berkas ini bukan kredensial rahasia.
3. Plugin Gradle `com.google.gms.google-services` sudah terpasang di `android/settings.gradle.kts` dan `android/app/build.gradle.kts`.
4. `AndroidManifest.xml` mengatur ikon notifikasi (`ic_stat_tracktify`) dan mengaktifkan Firebase Installation ID.
5. Logika push ada di `lib/features/notifications/` (`push_messaging_service.dart`, `push_device_repository.dart`, `notification_navigation.dart`).

Untuk memakai project Firebase milik sendiri, buat aplikasi Android dengan nama paket yang sama di Firebase Console, ganti `google-services.json`, lalu buat ulang `firebase_options.dart` dengan FlutterFire CLI.

### Konfigurasi sisi server (satu kali, oleh pemegang Supabase)

Langkah lengkap dan tabel pemecahan masalah ada di [`supabase/FCM_SETUP.md`](supabase/FCM_SETUP.md). Ringkasnya:

1. Aktifkan **Firebase Cloud Messaging API** di Google Cloud Console untuk project `tracktify-f0b5f`, lalu buat service account pengirim dan unduh kunci JSON-nya.
2. Jalankan `supabase/notifications.sql` dan `supabase/push_devices.sql` di SQL Editor.
3. Di **Edge Functions, Secrets**, isi `FIREBASE_SERVICE_ACCOUNT_JSON` (isi JSON service account) dan `TRACKTIFY_WEBHOOK_SECRET` (secret acak minimal 32 byte).
4. Deploy fungsi pengirim:
   ```bash
   supabase functions deploy send-push --project-ref <PROJECT_REF> --no-verify-jwt
   ```
   Pemeriksaan JWT dimatikan khusus untuk fungsi ini. Sebagai gantinya fungsi memeriksa header rahasia `x-tracktify-webhook-secret` sebelum memproses data.
5. Di **Database, Webhooks**, buat webhook `tracktify-notification-push` pada tabel `public.notifications`, event **INSERT** saja, tujuan Edge Function `send-push`, dan header `x-tracktify-webhook-secret` bernilai sama dengan secret di langkah 3.

Pengingat tenggat berjalan lewat job terjadwal di database (setiap 5 menit). Penjelasan kontrak dan status penerapannya ada di [`supabase/NOTIFICATION_UPGRADE.md`](supabase/NOTIFICATION_UPGRADE.md).

### Mencoba notifikasi

1. Pasang aplikasi di Android dengan Google Play services, login, lalu buka inbox (ikon lonceng di Task List) dan ketuk **Aktifkan Notifikasi**.
2. Dengan akun kedua, buat aktivitas yang menghasilkan notifikasi, misalnya mengundang akun pertama ke sebuah project.
3. Cek tiga kondisi: aplikasi di foreground (inbox dan badge berubah lewat Realtime), di background, dan setelah ditutup (pesan muncul di tray, ketukan membuka inbox).
4. Jika push tidak muncul, cek **Edge Functions, send-push, Logs** di dashboard Supabase.

Catatan: setelah **Force stop** dari pengaturan Android, aplikasi perlu dibuka sekali lagi sebelum bisa menerima push.

## Struktur folder

```
tracktify/
├── lib/
│   ├── main.dart
│   ├── firebase_options.dart
│   ├── app/                 router.dart, theme.dart
│   ├── core/                supabase_config.dart, models/, widgets/, dummy_data.dart
│   └── features/
│       ├── auth/            Landing, Sign Up, Login, repository auth
│       ├── task_list/       Task List dan kartu project
│       ├── join/            Join Task, Members Management, Join Requests
│       ├── profile/         Profile, foto, akun terhubung
│       ├── project/         Manage Task dan Task Details
│       ├── notifications/   Inbox, push FCM, registrasi perangkat, navigasi notifikasi
│       └── password/        Forgot Password, OTP, Set New Password
├── android/app/             google-services.json (konfigurasi klien Firebase)
├── supabase/                skrip SQL (skema, RLS, fungsi, storage, notifikasi)
│   ├── functions/send-push/ Edge Function pengirim push ke FCM
│   ├── FCM_SETUP.md         panduan penyiapan push
│   └── NOTIFICATION_UPGRADE.md
├── test/                    widget test dan unit test
├── docs/                    dokumen tim, termasuk PANDUAN_GIT.md
└── README.md
```

Pola kode per fitur: layar tidak memanggil Supabase secara langsung. Layar membaca data lewat provider Riverpod, dan provider memanggil repository.

## Pengujian

Menjalankan seluruh tes:
```bash
flutter test
```

Menjalankan satu berkas:
```bash
flutter test test/members_join_requests_test.dart
```

Tes notifikasi ada di `test/notifications_test.dart`, `notification_repository_test.dart`, `notification_navigation_test.dart`, dan `push_messaging_test.dart`.

Tes Edge Function `send-push` (butuh Deno dan Node dengan dukungan TypeScript bawaan):
```bash
deno check supabase/functions/send-push/index.ts
node --test supabase/functions/send-push/handler_test.mjs
```

Cakupan saat ini dapat ditambah seiring fitur selesai. Syarat proyek akhir meminta unit test dan widget test.

## Build dan rilis

Membuat APK rilis:
```bash
flutter build apk --release
```
Hasilnya ada di `build/app/outputs/flutter-apk/app-release.apk`.

Kode dikumpulkan di repositori GitHub, dan aplikasi dirilis lewat GitHub Release: buka **Releases, Draft a new release**, beri tag versi (misalnya `v1.0.0`), lampirkan berkas APK, lalu publikasikan.

## Alur kerja Git

Panduan lengkap ada di `docs/PANDUAN_GIT.md`. Ringkasannya:

1. `main` berisi versi stabil dan hanya diisi di akhir. `develop` adalah tempat semua fitur digabung.
2. Tiap fitur dikerjakan di branch `feature/nama-fitur` yang dibuat dari `develop` terbaru.
3. Jangan push langsung ke `main` atau `develop`. Semua perubahan lewat Pull Request dan dicek satu teman.
4. Pesan commit diawali `feat:`, `fix:`, `docs:`, `chore:`, atau `test:`.
5. Tiap orang hanya mengubah folder fiturnya sendiri. File bersama (`main.dart`, `router.dart`, `theme.dart`, `pubspec.yaml`, `core/models/`, skrip SQL) dikabari dulu ke grup.
6. Setelah pull, jalankan `flutter pub get`.

## Keamanan

1. URL dan anon key Supabase boleh berada di kode selama RLS aktif.
2. Kunci `service_role` tidak boleh masuk repositori maupun grup.
3. Kunci service account Firebase (`FIREBASE_SERVICE_ACCOUNT_JSON`) dan `TRACKTIFY_WEBHOOK_SECRET` hanya disimpan di Supabase Edge Functions Secrets. Jangan masuk ke kode, SQL, log, atau chat. Berkas `google-services.json` berbeda dan boleh berada di repositori.
4. Repositori bersifat **Private**, dan akun GitHub wajib memakai verifikasi dua langkah.
5. Folder `.idea/` dan berkas pribadi tidak perlu masuk repositori.

## Pemecahan masalah

**Build gagal: Android Gradle Plugin lebih rendah dari versi minimum Flutter**
Penyebabnya versi Flutter di laptop lebih baru dari versi plugin di proyek. Solusi yang benar adalah menaikkan versi AGP di `android/settings.gradle.kts` lewat satu Pull Request untuk seluruh tim. Untuk sementara, jalankan:
```bash
flutter run --android-skip-build-dependency-validation
```

**Build gagal: plugin butuh `compileSdk` lebih tinggi**
Hindari menambah paket yang mensyaratkan SDK lebih baru dari yang dipakai proyek. Kalau tidak terhindarkan, naikkan `compileSdk` di `android/app/build.gradle.kts` setelah disepakati tim, dan pastikan Android SDK Platform yang sesuai terpasang di semua laptop.

**Login gagal atau semua data kosong**
1. Cek URL di `lib/core/supabase_config.dart`. URL tidak boleh berakhiran `/rest/v1/`.
2. Data kosong setelah RLS diaktifkan biasanya berarti aturannya perlu disesuaikan. Laporkan ke pemegang database.

**Foto profil gagal diunggah**
Pastikan `supabase/profile_storage.sql` sudah dijalankan dan bucket `avatars` ada dengan status Public.

**Push notification tidak muncul**
1. Pastikan perangkat punya Google Play services dan izin notifikasi aplikasi aktif.
2. Buka inbox dan ketuk **Aktifkan Notifikasi** agar perangkat terdaftar.
3. Pastikan Edge Function `send-push`, secret Firebase, dan Database Webhook sudah disiapkan, lalu cek log fungsinya. Tabel gejala lengkap ada di `supabase/FCM_SETUP.md`.
4. Jika baru Force stop, buka aplikasi sekali lagi.

**Build gagal: `google-services.json` tidak ditemukan atau paket tidak cocok**
Pastikan `android/app/google-services.json` ada dan nama paketnya `com.tracktify.tracktify`, sama dengan `applicationId` di Gradle.

**Aplikasi error aneh setelah pull**
```bash
flutter pub get
flutter clean
flutter run
```