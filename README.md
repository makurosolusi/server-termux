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
2. In Termux (`NAME` = server and tunnel name, e.g. `poco2`; copy your `.pub` file to the phone, or pipe it: `... --ssh-key - < key.pub`):
   ```sh
   pkg upgrade -y && pkg install -y git
   git clone https://github.com/makurosolusi/server-termux ~/server-termux
   sh ~/server-termux/install.sh NAME --ssh-key ~/my-key.pub   # your public key, see "SSH keys" below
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

SSH keys: pass your own public key with `--ssh-key` (a `.pub` file, or `-` for stdin; several keys in one
file are fine). Only `TYPE BASE64 [comment]` lines are accepted: private keys, option prefixes such as
`command="..."` and anything else are refused before any change, and only the key type and fingerprint are
printed. Without the flag the keys already in `~/.ssh/authorized_keys` keep working, so a repair rerun needs
no flag; with no key at all the installer stops before changing anything and password login stays on.
Keys are only added (deduplicated), never removed. Password login is turned off once a key is installed.

**Migration (0.2.2 and earlier):** those versions shipped the maintainer's public key in this repo and added it
to every phone they installed. If you ran one, see whether it is on your phone and remove it. Its fingerprint is
`SHA256:bGxOit3pqW9XXs+LI1Nyijnpff++9bSFZ8mrQqSm9iw`. Make sure your own key works first (`ssh-keygen -lf ~/.ssh/authorized_keys`
lists every key with its fingerprint), because with password login off the last key is your only way in:
```sh
cd ~/.ssh && cp authorized_keys authorized_keys.bak
while read -r l; do printf '%s\n' "$l" | ssh-keygen -lf - 2>/dev/null | grep -qF 'SHA256:bGxOit3pqW9XXs+LI1Nyijnpff++9bSFZ8mrQqSm9iw' || printf '%s\n' "$l"; done < authorized_keys.bak > authorized_keys
ssh-keygen -lf authorized_keys   # the fingerprint above must be gone
```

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
