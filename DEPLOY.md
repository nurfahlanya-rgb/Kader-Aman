# Publikasi Kaderisasi Aman

## 1. Siapkan Supabase

1. Buat proyek di Supabase.
2. Buka **SQL Editor**, lalu jalankan seluruh isi `supabase-schema.sql`.
3. Buat pengguna admin melalui **Authentication → Users** dengan email dan password kuat.
4. Di SQL Editor, berikan role admin kepada pengguna tersebut:

   ```sql
   update auth.users
   set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"role":"admin"}'::jsonb
   where email = 'EMAIL_ADMIN_ANDA';
   ```

5. Salin **Project URL** dan **anon/publishable key** dari pengaturan API proyek. Jangan pernah menyalin `service_role` key ke situs.
6. Isi nilai `supabaseUrl` dan `supabaseAnonKey` pada `config.js`. Kunci anon/publishable memang digunakan di browser; hak aksesnya dibatasi oleh fungsi database dan role.

Survei tidak menyimpan nama/NIM. Laporan anonim juga tidak menyimpan identitas. Laporan teridentifikasi dan pendaftaran mentoring menyimpan nama/NIM di Supabase. Nama dan status pendaftar mentoring ditampilkan di halaman publik, sedangkan NIM hanya ditampilkan di panel admin. Batasi akses proyek dan tetapkan kebijakan retensi/penghapusan data sebelum menerima laporan nyata.

## 2. Terbitkan di Netlify

1. Masuk ke Netlify dan pilih **Add new site → Deploy manually**.
2. Unggah folder situs yang berisi `index.html`, `config.js`, dan `netlify.toml`.
3. Gunakan URL `*.netlify.app` yang diberikan Netlify untuk membuka situs.

Situs ini berupa halaman statis; database Supabase membuat kiriman terlihat lintas perangkat. Jangan mengunggah file yang berisi `service_role` key atau kredensial admin.
