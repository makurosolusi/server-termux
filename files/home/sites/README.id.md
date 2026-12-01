[English](README.md) | Bahasa Indonesia

# Sites di HP ini

HP Android (Termux) ini, `@NAME@` (`ssh @NAME@`, tunnel Cloudflare `@NAME@`), dipakai sebagai server. Setiap website adalah **satu folder** di `~/sites/` dan **satu entri** di `~/sites/apps.json`, dan berjalan sebagai **service runit** sendiri bernama `site-<nama>`. Site dibuat dan dikelola oleh **Panel Termux** (0.7.0+).

```
Internet → Cloudflare → cloudflared (di HP) → http://localhost:<PORT> → app
runit (Termux:Boot) ─┬─ sshd, postgres, cloudflared
                     └─ site-<nama> ── semua app di ~/sites
```

- **runit** menjaga sshd, postgres, cloudflared, dan setiap `site-<nama>` tetap hidup (yang crash dinyalakan lagi), lalu menyalakan semuanya setelah reboot (lewat Termux:Boot). pm2 **tidak dipakai** lagi.
- **Panel Termux** memasang watchdog (`~/panel/panel-watchdog`, job 4271, tiap 15 menit) yang menyalakan runit lagi bila Android mematikannya. `install.sh` tidak lagi menjadwalkan job sendiri.
- **cloudflared** membuka domain publik tanpa perlu IP publik.
- **postgres** satu instance, hanya bisa diakses dari HP sendiri (localhost).

## Daftar site

| Site | Domain | Port | Database |
|---|---|---|---|
| *(belum ada)* | | | |

> Tambah baris di tabel ini setiap kali menambah site.

## Situs buatan panel

- **`~/sites/apps.json`** (chmod 600, berisi nilai env): daftar situs. `install.sh` membuatnya sebagai `[]` hanya bila belum ada dan tidak pernah menimpanya. File ini **dikelola panel, jangan diedit tangan**.
- Setiap entri menjadi service runit `$PREFIX/var/service/site-<nama>`. Situs yang dihentikan di panel tetap berhenti setelah reboot.
- Jangan hapus folder situs lewat ssh tanpa menghapus situsnya di panel.
- HP yang situsnya masih berjalan di pm2 (`$PREFIX/var/service/pm2` tanpa file `down`) ditolak `install.sh` sebelum ada yang diubah: jalankan dulu `panel move-sites` (lihat `panel docs pm2`).

## Isi folder sebuah site

```
~/sites/<site>/
├── app     binary aplikasi (Bun single binary, dijalankan lewat grun)
├── .env    konfigurasi + rahasia (chmod 600, JANGAN di-cat/di-share)
└── data/   data milik app
```

| Apa | Lokasi |
|---|---|
| Daftar situs | `~/sites/apps.json` (dikelola panel) |
| Log situs | `$PREFIX/var/log/sv/site-<nama>/current` (dirotasi svlogd) |
| Service runit situs | `$PREFIX/var/service/site-<nama>/` |
| Routing domain | `~/.cloudflared/config.yml` |
| Data postgres | `$PREFIX/var/lib/postgresql` |

## Perintah sehari-hari

Lewat `ssh @NAME@ '…'`, tambahkan `export SVDIR=$PREFIX/var/service;` di depan.

```sh
sv status site-<nama>                  # status satu situs
sv restart site-<nama>                 # restart (misalnya setelah mengubah .env)
tail -50 $PREFIX/var/log/sv/site-<nama>/current   # log
sv status sshd postgres cloudflared    # service lainnya
```

Hentikan, nyalakan, dan hapus situs lewat panel, supaya `apps.json` dan service-nya tetap sama.

## Menambah site baru

Contoh: nama site `blog`, port `3006`, domain `blog.example.com`.

1. **Folder dan binary.** Build di komputer dengan `bun build --compile --target=bun-linux-arm64`, lalu:
   ```sh
   mkdir -p ~/sites/blog
   rsync --partial -t <binary> @NAME@:sites/blog/app      # dari komputer; ulangi bila koneksi putus
   chmod +x ~/sites/blog/app
   ```
2. **`.env`** dengan **port unik** (cek tabel di atas):
   ```sh
   cd ~/sites/blog && umask 077 && nano .env   # minimal PORT=3006, ditambah env yang dibutuhkan app
   ```
3. **Database** (jika perlu):
   ```sh
   psql -U postgres -c "CREATE ROLE blog LOGIN;" -c "CREATE DATABASE blog OWNER blog;"
   psql -U postgres -c "\password blog"   # ketik password-nya, jangan ditulis di command
   # DATABASE_URL=postgres://blog:<password>@127.0.0.1:5432/blog  → masukkan ke .env
   ```
   Untuk menjalankan migrasi dari komputer, buka tunnel dulu: `ssh -N -L 15432:127.0.0.1:5432 @NAME@`.
4. **Daftarkan di panel.** Buat situsnya di sana (nama `blog`, folder `~/sites/blog`, port `3006`). Panel menulis `apps.json` dan menyalakan service `site-blog`.
5. **Domain.** Tambahkan di `~/.cloudflared/config.yml`, **di atas** baris `- service: http_status:404`:
   ```yaml
     - hostname: blog.example.com
       service: http://localhost:3006
   ```
   Lalu jalankan:
   ```sh
   cloudflared tunnel route dns @NAME@ blog.example.com
   sv restart cloudflared
   ```
6. Tambahkan baris di **Daftar site** di atas.

## Update versi app

```sh
rsync --partial -t <binary-baru> @NAME@:sites/<site>/app.new    # dari komputer
cd ~/sites/<site> && mv app app.prev && mv app.new app && chmod +x app && sv restart site-<site>
# rollback: mv app.prev app && sv restart site-<site>
```

## Backup database

```sh
mkdir -p ~/backups
pg_dump -U postgres -Fc <db> > ~/backups/<db>-$(date +%F).dump
# restore: pg_restore -U postgres -d <db> --clean ~/backups/<file>.dump
```

> Backup yang hanya tersimpan di HP ikut hilang kalau HP rusak. Salin ke komputer atau cloud secara berkala.

## Hal yang perlu diingat

- **Jangan `cat .env`** atau menampilkannya di layar/chat.
- **Jangan `pkill -f <nama>` / `pgrep -f` lewat ssh**, karena bisa ikut membunuh shell ssh-nya sendiri.
- Setelah `pkg upgrade` yang ikut meng-upgrade `openssh`, jalankan `sv restart sshd`.
- Kalau runit mati keras, script `run` situs mengakhiri salinan yatim di `~/sites/<site>` sebelum menyalakan yang baru.

## Kalau ada masalah

| Gejala | Cek |
|---|---|
| Domain error 502/1033 | `sv status site-<nama> cloudflared`, lalu lihat log keduanya |
| App terus restart | `tail -50 $PREFIX/var/log/sv/site-<nama>/current` (`EADDRINUSE` = port bentrok) |
| `sv status` bilang tidak ada yang disupervisi | runit tidak jalan: `sh ~/bin/ensure-services manual`, atau tunggu watchdog panel (`$PREFIX/var/log/panel-watchdog/log`) |
| Setelah reboot tidak hidup | Pastikan layar sudah di-unlock sekali, cek ada baris `by=boot` di `~/.termux/ensure.log`, lalu periksa pengaturan HP di `~/README.md` |
| ssh tidak bisa | Kalau timeout: cek Tailscale di HP dan komputer. Kalau refused: di Termux HP jalankan `sv up $PREFIX/var/service/sshd` (atau `sshd`) |
| Ada yang lain rusak | `sh ~/server-termux/install.sh @NAME@` (aman dijalankan ulang) |
