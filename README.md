# server-termux (retired)

**This repo is retired and archived. Use [Panel Termux](https://github.com/makurosolusi/panel-termux) 0.8.0 or newer instead:
`panel init` is now the only installer for a Termux server phone.**

Two installers doubled the work and let bugs slip through (the SSH key leak fixed in 0.2.3 lived only here), so
everything that touches the phone now lives in Panel Termux: packages, runit, sshd with key-only login,
PostgreSQL, the Cloudflare tunnel, Termux:Boot, the watchdog, the sites, and the guides on the phone
(`~/README.md`, `~/CLAUDE.md`, `~/sites/README.md`).

## New phone

1. Install **Termux**, **Termux:Boot** and **Termux:API** from F-Droid or GitHub (not the Play Store). Open
   Termux:Boot once.
2. In Termux, run the install line from the
   [Panel Termux README](https://github.com/makurosolusi/panel-termux#install-on-your-phone):
   ```sh
   cd && curl -fL --retry 3 -o panel-termux https://github.com/makurosolusi/panel-termux/releases/latest/download/panel && chmod +x panel-termux && ./panel-termux init
   ```
   Add `--ssh-key <your .pub file, https URL or ->` to set up sshd with key-only login.

## A phone set up with server-termux

Nothing needs to be undone. Run `panel init` (or the install line above if the panel is not installed yet).
It keeps your PostgreSQL data, `~/sites/apps.json`, `~/.cloudflared/` and `~/.ssh/authorized_keys`, and only
adds what is missing. Guides on the phone that you never edited are replaced by the current English ones (with
Indonesian copies); a guide you edited is left alone. Your `~/.termux/boot/start-services` keeps starting
runit at boot. `~/server-termux` can be deleted afterwards; do not run `install.sh` again.

## Migration (0.2.2 and earlier): the maintainer's SSH key

Those versions shipped the maintainer's public key in this repo and added it to every phone they installed. If
you ran one, see whether it is on your phone and remove it. Its fingerprint is
`SHA256:bGxOit3pqW9XXs+LI1Nyijnpff++9bSFZ8mrQqSm9iw`. Make sure your own key works first
(`ssh-keygen -lf ~/.ssh/authorized_keys` lists every key with its fingerprint), because with password login off
the last key is your only way in:
```sh
cd ~/.ssh && cp authorized_keys authorized_keys.bak
while read -r l; do printf '%s\n' "$l" | ssh-keygen -lf - 2>/dev/null | grep -qF 'SHA256:bGxOit3pqW9XXs+LI1Nyijnpff++9bSFZ8mrQqSm9iw' || printf '%s\n' "$l"; done < authorized_keys.bak > authorized_keys
ssh-keygen -lf authorized_keys   # the fingerprint above must be gone
```
