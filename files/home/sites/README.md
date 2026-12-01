English | [Bahasa Indonesia](README.id.md)

# Sites on this phone

This Android phone (Termux), `@NAME@` (`ssh @NAME@`, Cloudflare tunnel `@NAME@`), is used as a server. Every website is **one folder** in `~/sites/` and **one entry** in `~/sites/apps.json`, and runs as its own **runit service** named `site-<name>`. Sites are created and managed by **Panel Termux** (0.7.0+).

```
Internet → Cloudflare → cloudflared (on the phone) → http://localhost:<PORT> → app
runit (Termux:Boot) ─┬─ sshd, postgres, cloudflared
                     └─ site-<name> ── one service per app in ~/sites
```

- **runit** keeps sshd, postgres, cloudflared and every `site-<name>` running (a crashed one is restarted) and starts them again after a reboot (via Termux:Boot). pm2 is **not used** any more.
- **Panel Termux** installs a watchdog (`~/panel/panel-watchdog`, job 4271, every 15 minutes) that starts runit again if Android killed it. `install.sh` no longer schedules a job of its own.
- **cloudflared** exposes public domains without needing a public IP.
- **postgres** is a single instance, reachable only from the phone itself (localhost).

## Site list

| Site | Domain | Port | Database |
|---|---|---|---|
| *(none yet)* | | | |

> Add a row to this table every time you add a site.

## Sites created by the panel

- **`~/sites/apps.json`** (chmod 600, it holds env values): the list of sites. `install.sh` creates it as `[]` only when it is missing and never overwrites it. It is **managed by the panel, do not edit it by hand**.
- Every entry becomes a runit service `$PREFIX/var/service/site-<name>`. Stopping a site in the panel survives a reboot.
- Do not delete a site's folder over ssh without deleting the site in the panel.
- A phone that still runs its sites with pm2 (`$PREFIX/var/service/pm2` without a `down` file) is refused by `install.sh` before anything changes: run `panel move-sites` (see `panel docs pm2`) first.

## What is inside a site folder

```
~/sites/<site>/
├── app     application binary (Bun single binary, run through grun)
├── .env    configuration + secrets (chmod 600, do NOT cat/share it)
└── data/   the app's own data
```

| What | Where |
|---|---|
| Site list | `~/sites/apps.json` (managed by the panel) |
| Site logs | `$PREFIX/var/log/sv/site-<name>/current` (rotated by svlogd) |
| Site runit service | `$PREFIX/var/service/site-<name>/` |
| Domain routing | `~/.cloudflared/config.yml` |
| Postgres data | `$PREFIX/var/lib/postgresql` |

## Everyday commands

Over `ssh @NAME@ '…'`, prefix the command with `export SVDIR=$PREFIX/var/service;`.

```sh
sv status site-<name>                  # state of one site
sv restart site-<name>                 # restart (for example after changing .env)
tail -50 $PREFIX/var/log/sv/site-<name>/current   # logs
sv status sshd postgres cloudflared    # the other services
```

Stop, start and delete sites in the panel, so `apps.json` and the service stay in step.

## Adding a new site

Example: site name `blog`, port `3006`, domain `blog.example.com`.

1. **Folder and binary.** Build on your computer with `bun build --compile --target=bun-linux-arm64`, then:
   ```sh
   mkdir -p ~/sites/blog
   rsync --partial -t <binary> @NAME@:sites/blog/app      # from your computer; rerun if the connection drops
   chmod +x ~/sites/blog/app
   ```
2. **`.env`** with a **unique port** (check the table above):
   ```sh
   cd ~/sites/blog && umask 077 && nano .env   # at minimum PORT=3006, plus any env the app needs
   ```
3. **Database** (if needed):
   ```sh
   psql -U postgres -c "CREATE ROLE blog LOGIN;" -c "CREATE DATABASE blog OWNER blog;"
   psql -U postgres -c "\password blog"   # type the password at the prompt, do not put it in the command
   # DATABASE_URL=postgres://blog:<password>@127.0.0.1:5432/blog  → put it in .env
   ```
   To run migrations from your computer, open a tunnel first: `ssh -N -L 15432:127.0.0.1:5432 @NAME@`.
4. **Register it in the panel.** Create the site there (name `blog`, folder `~/sites/blog`, port `3006`). The panel writes `apps.json` and starts the `site-blog` service.
5. **Domain.** Add this to `~/.cloudflared/config.yml`, **above** the `- service: http_status:404` line:
   ```yaml
     - hostname: blog.example.com
       service: http://localhost:3006
   ```
   Then run:
   ```sh
   cloudflared tunnel route dns @NAME@ blog.example.com
   sv restart cloudflared
   ```
6. Add a row to the **Site list** above.

## Updating an app version

```sh
rsync --partial -t <new-binary> @NAME@:sites/<site>/app.new    # from your computer
cd ~/sites/<site> && mv app app.prev && mv app.new app && chmod +x app && sv restart site-<site>
# rollback: mv app.prev app && sv restart site-<site>
```

## Database backup

```sh
mkdir -p ~/backups
pg_dump -U postgres -Fc <db> > ~/backups/<db>-$(date +%F).dump
# restore: pg_restore -U postgres -d <db> --clean ~/backups/<file>.dump
```

> A backup that only lives on the phone is lost if the phone breaks. Copy it to your computer or the cloud regularly.

## Things to remember

- **Never `cat .env`** or show it on screen/in chat.
- **Never run `pkill -f <name>` / `pgrep -f` over ssh**, because it can kill the ssh shell itself.
- After a `pkg upgrade` that also upgrades `openssh`, run `sv restart sshd`.
- If runit is killed hard, a site's `run` script ends the orphaned copy under `~/sites/<site>` before it starts a new one.

## Troubleshooting

| Symptom | Check |
|---|---|
| Domain shows 502/1033 | `sv status site-<name> cloudflared`, then read the logs of both |
| App keeps restarting | `tail -50 $PREFIX/var/log/sv/site-<name>/current` (`EADDRINUSE` = port conflict) |
| `sv status` says nothing is supervised | runit is not running: `sh ~/bin/ensure-services manual`, or wait for the panel watchdog (`$PREFIX/var/log/panel-watchdog/log`) |
| Not running after a reboot | Make sure the screen was unlocked once, check for a `by=boot` line in `~/.termux/ensure.log`, then review the phone settings in `~/README.md` |
| Cannot ssh | If it times out: check Tailscale on the phone and the computer. If refused: in Termux on the phone run `sv up $PREFIX/var/service/sshd` (or `sshd`) |
| Anything else is broken | `sh ~/server-termux/install.sh @NAME@` (safe to rerun) |
