# Changelog

## [0.4.0] - 2026-12-06

The repo is retired and archived: Panel Termux 0.8.0 or newer (`panel init`) is the only installer.
See [Panel Termux](https://github.com/makurosolusi/panel-termux).

### Changed
- The README now points to Panel Termux and keeps the SSH key migration note for phones installed with 0.2.2
  or earlier. New phones: install Termux, Termux:Boot and Termux:API, then run the Panel Termux install line
  (`panel init`).
- A phone set up with server-termux needs nothing undone: run `panel init`. It keeps the data, sites, tunnel and
  SSH keys, and replaces the guides on the phone you never edited with the current ones.

### Removed
- Support. `install.sh` stays in the history but gets no more fixes; do not run it on new phones.

## [0.3.0] - 2026-12-06

Needs Panel Termux 0.7.0 or newer. Includes the 0.2.3 SSH key fix (below).

### Security
- **The maintainer's SSH public key is no longer shipped.** 0.2.2 and earlier included it as `authorized_keys`
  and `install.sh` added it to every phone it installed, then turned off password login. The file is removed
  (and git-ignored) and the installer adds only keys you give it. See the README migration note to find and
  remove the old key on a phone you installed earlier.

### Added
- `sh install.sh NAME [--ssh-key <file|->]`: your public key(s) from a file or stdin. Lines must be a known
  key type plus base64 (private keys, option prefixes and other text are refused); only type and fingerprint are
  printed. Keys are deduplicated and never removed, and a missing final newline in `authorized_keys` no longer
  merges two keys. Without the flag, keys already in `~/.ssh/authorized_keys` are used.

### Changed
- With no key at all, `install.sh` stops before changing anything and never turns off password login.
- Unknown arguments print the usage and exit 2 with nothing changed.
- **pm2 is gone.** `install.sh` no longer installs or starts pm2, `nodejs-lts`, `pm2-logrotate`, the pm2 runit
  service or `~/sites/ecosystem.config.js`, so a rerun cannot start sites twice beside Panel Termux 0.7.0, which
  runs each site as its own runit service `site-<name>`. It installs `util-linux` (flock/setsid) instead.
- `~/sites` is created and `~/sites/apps.json` is written as `[]` with mode 600, both only when absent.
- `ensure-services` is no longer scheduled by the installer (Panel Termux's `panel-watchdog`, job 4271, does
  that) and starts runsvdir only when none is alive. The boot start and the wake lock stay. An older
  `ensure-services` job is cancelled, only if `termux-job-scheduler --pending` lists it.
- The docs on the phone (`~/README.md`, `~/CLAUDE.md`, `~/sites/README*.md`) describe runit sites instead of pm2.
  Only new phones get the new text.

### Removed
- `files/sv/pm2` and `files/sites/ecosystem.config.js`.

### Breaking
- `install.sh` stops before any change on a phone whose `$PREFIX/var/service/pm2` has no `down` file. Move the
  sites first with `panel move-sites`.

## [0.2.3] - 2026-12-06

### Security
- **The maintainer's SSH public key is no longer shipped.** 0.2.2 and earlier included it as `authorized_keys`
  and `install.sh` added it to every phone it installed, then turned off password login. The file is removed
  (and git-ignored) and the installer adds only keys you give it. See the README migration note to find and
  remove the old key (fingerprint `SHA256:bGxOit3pqW9XXs+LI1Nyijnpff++9bSFZ8mrQqSm9iw`) on a phone you installed earlier.

### Added
- `sh install.sh NAME [--ssh-key <file|->]`: your public key(s) from a file or stdin. Lines must be a known
  key type plus base64 (private keys, option prefixes and other text are refused); only type and fingerprint are
  printed. Keys are deduplicated and never removed, and a missing final newline in `authorized_keys` no longer
  merges two keys.

### Changed
- **Breaking:** a fresh install needs `--ssh-key`. With no key at all, `install.sh` stops before changing
  anything and never turns off password login. A rerun on a phone that already has a key needs nothing: the keys in
  `~/.ssh/authorized_keys` are used.
- Unknown arguments print the usage and exit 2 with nothing changed.

## [0.2.2] - 2026-11-28

### Changed
- `~/sites/README.md` is now written in English. The Indonesian version is kept in the repo as
  `files/home/sites/README.id.md` (not installed on the phone). Only new phones get the new text.

## [0.2.1] - 2026-11-27

### Changed
- The comments in `~/sites/ecosystem.config.js` and the PM2 service run script are now in English,
  and a broken `apps.json` is logged as `[ecosystem] apps.json skipped: …` (was `apps.json dilewati: …`).
  Only new phones get the new text; nothing else in the templates changed, and Panel Termux still
  accepts the previous template as it is.

## [0.2.0] - 2026-11-27

### Added
- Ready for Panel Termux: `~/sites/ecosystem.config.js` also loads the sites the panel creates from
  `~/sites/apps.json` (installed as `[]`, never overwritten on rerun). A missing, empty or broken
  `apps.json`, or an entry whose binary is not there yet, is skipped instead of stopping PM2.
- `pm2-guard` keep-alive app (`sleep infinity`) so PM2 stays up on a phone with no sites yet.
  Do not delete it; see `~/sites/README.md` ("Situs buatan panel").

### Changed
- The PM2 service exports `PM2_HOME=~/.pm2` explicitly.
- Only new phones get the new template; phones already running keep their own `ecosystem.config.js`.

## [0.1.0] - 2026-11-25

### Added
- `install.sh NAME` turns a fresh Termux into an always-on server: sshd (key only), PostgreSQL
  (localhost), PM2 with an empty app list and a Cloudflare Tunnel named `NAME`, all under runit.
- Services start on boot via Termux:Boot and are rechecked every 15 minutes by termux-job-scheduler.
- Safe to rerun as a repair: installs only missing packages and keeps data, the app list, the
  tunnel config and the docs on the phone.
- Operating guides on the phone: `~/README.md`, `~/sites/README.md` and `~/CLAUDE.md` (= `~/AGENTS.md`).
