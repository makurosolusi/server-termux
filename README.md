# server-termux

Turn an Android phone into an always-on server for Bun single-binary web apps, the same way
the POCO production phone is set up, minus the apps: sshd (key only), PostgreSQL (localhost),
and a Cloudflare Tunnel, all under runit. Everything starts on boot via Termux:Boot. Sites are
not installed here: Panel Termux (0.7.0+) runs each site as its own runit service `site-<name>` (list in
`~/sites/apps.json`) and its watchdog restarts runit every 15 minutes. pm2 and Node are no longer installed.

`install.sh` is idempotent. Rerunning it repairs services without overwriting data, your site
list (`~/sites/apps.json`), the tunnel config or the docs on the phone.

## New phone

1. Install the apps from F-Droid or GitHub (not the Play Store): **Termux**, **Termux:Boot**,
   **Termux:API**. Install **Tailscale** and log in.
2. In Termux (`NAME` = server and tunnel name, e.g. `poco2`):
   ```sh
   pkg upgrade -y && pkg install -y git
   git clone https://github.com/makurosolusi/server-termux ~/server-termux
   sh ~/server-termux/install.sh NAME
   ```
3. Tunnel: `cloudflared tunnel login`, open the URL, pick the domain, then rerun
   `sh ~/server-termux/install.sh NAME`. It creates tunnel `NAME` and `~/.cloudflared/config.yml`.
4. Do the Android settings the installer prints (child process restrictions off, autostart,
   no battery restrictions, Tailscale always-on, open Termux:Boot once), then reboot and unlock.
5. On the computer, add to `~/.ssh/config`:
   ```
   Host NAME
     HostName <tailscale ip of the phone>
     Port 8022
     User <user printed by the installer>
     IdentityFile ~/.ssh/id_ed25519_frpc
   ```

**Phones that still run sites with pm2:** `install.sh` refuses to run (nothing is changed) while
`$PREFIX/var/service/pm2` exists without a `down` file. Move the sites with `panel move-sites` first.
A rerun also cancels a termux-job-scheduler job that runs `ensure-services` (left by an older
installer), but only if `termux-job-scheduler --pending` lists it.

`authorized_keys` in this repo is the public key that may log in. Password login is turned off.

## What is where on the phone

| | |
|---|---|
| `~/README.md`, `~/sites/README.md` | Operating guide: add a site, domain, database, backup |
| `~/CLAUDE.md` (= `~/AGENTS.md`) | Rules for AI agents working on the phone |
| `~/sites/apps.json` | Sites managed by Panel Termux (written by the panel, mode 600, created as `[]` only when absent) |
| `$PREFIX/var/service/*` | runit services, logs in `$PREFIX/var/log/sv/*/current` |
| `~/bin/ensure-services` | Boot start of runit (only when no runsvdir is alive), log in `~/.termux/ensure.log` |

Secrets (tunnel credentials, database passwords, app `.env`) are created on the phone and
never belong in this repo.

## Optional: containers

For software that is not a native binary (e.g. RustFS S3), install
[gvisor-termux](https://github.com/makurosolusi/gvisor-termux).
