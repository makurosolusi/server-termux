#!/data/data/com.termux/files/usr/bin/sh
# Usage: sh install.sh NAME [--ssh-key <file|->] — turn this Termux into an always-on server (sshd, postgres and
# cloudflared under runit, started on boot). Sites are runit services made by Panel Termux
# (0.7.0+), whose watchdog restarts runit every 15 min. Idempotent: rerun it to repair.
# SSH keys come only from --ssh-key (a public key file, or - for stdin) or from ~/.ssh/authorized_keys.
set -eu

usage() { echo "usage: sh install.sh NAME [--ssh-key <file|->]   (NAME: server and tunnel name, e.g. poco2; key: public key file, or - for stdin)" >&2; exit 2; }
die() { echo "install: $*" >&2; exit 1; }
NAME='' keysrc=''
while [ $# -gt 0 ]; do
  case $1 in
    --ssh-key) [ $# -ge 2 ] && [ -z "$keysrc" ] || usage; keysrc=$2; shift 2 ;;
    -?*) usage ;;
    *) [ -z "$NAME" ] || usage; NAME=$1; shift ;;
  esac
done
[ -n "$NAME" ] || usage
here=$(cd "$(dirname "$0")" && pwd)
export SVDIR=$PREFIX/var/service LOGDIR=$PREFIX/var/log
todo=

step() { printf '\n== %s\n' "$*"; }
later() { todo="$todo
  - $*"; }
missing() { for p; do dpkg -s "$p" >/dev/null 2>&1 || printf '%s ' "$p"; done; }
running() { sv status "$1" 2>/dev/null | grep -q '^run:'; }
# put SRC DEST [MODE]: copy from files/ with @NAME@ filled in, atomically.
put() { sed "s/@NAME@/$NAME/g" "$here/files/$1" > "$2.new" && chmod "${3:-644}" "$2.new" && mv "$2.new" "$2"; }
# Docs and the site list belong to the user after the first install.
put_once() { [ -f "$2" ] || put "$@"; }
svc_log() { mkdir -p "$SVDIR/$1/log" && ln -sf "$PREFIX/share/termux-services/svlogger" "$SVDIR/$1/log/run"; }
# Removing `down` does not start a service whose runsv is already running, so also `sv up`.
sv_on() {
  rm -f "$SVDIR/$1/down"
  i=0
  until sv status "$1" >/dev/null 2>&1; do
    i=$((i + 1)); [ $i -le 15 ] || die "runsv for $1 did not start (see $LOGDIR/sv/$1/current)"
    sleep 1
  done
  sv up "$1"
}

[ -d "${PREFIX:-}/bin" ] || die "run this inside Termux"
case $NAME in *[!a-z0-9-]*) die "NAME may only contain a-z, 0-9 and -" ;; esac
# A phone whose sites still run under pm2 must be moved by the panel first: starting runit sites
# beside pm2 would run every site twice. Checked before anything is changed.
[ ! -d "$SVDIR/pm2" ] || [ -f "$SVDIR/pm2/down" ] ||
  die "this phone still runs its sites with pm2 ($SVDIR/pm2 has no 'down'). Nothing was changed. Move the sites first: panel move-sites (see: panel docs pm2)"

# SSH keys, validated before anything is changed. Only "TYPE BASE64" lines are accepted (comments and blank
# lines skipped): a private key, an options prefix (command="...") or any other text is refused. Key text is
# never printed, only its type and fingerprint.
ak=$HOME/.ssh/authorized_keys
keys=
if [ -n "$keysrc" ]; then
  if [ "$keysrc" = - ]; then raw=$(cat); else [ -f "$keysrc" ] || die "cannot read key file $keysrc"; raw=$(cat "$keysrc"); fi
  keys=$(printf '%s\n' "$raw" | awk '
    { sub(/\r$/, "") }
    /^[ \t]*(#|$)/ { next }
    $1 !~ /^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh\.com|sk-ecdsa-sha2-nistp256@openssh\.com)$/ || $2 !~ /^[A-Za-z0-9+\/]+=?=?$/ || length($2) < 20 {
      print "install: --ssh-key line " NR " is not a public key line (want: TYPE BASE64 [comment]); nothing was changed" > "/dev/stderr"; exit 1 }
    { print $1, $2 }') || exit 1
  [ -n "$keys" ] || die "no public key found in --ssh-key input"
  printf '%s\n' "$keys" | while read -r t b; do
    if command -v ssh-keygen >/dev/null 2>&1; then
      printf '%s %s\n' "$t" "$b" | ssh-keygen -lf - 2>/dev/null | awk '{ print "key: " $NF, $2 }' | grep . ||
        die "--ssh-key holds a $t line that is not a valid public key; nothing was changed"
    else echo "key: $t"; fi
  done
fi
have_ak() { [ -f "$ak" ] && grep -qv '^[[:space:]]*\(#\|$\)' "$ak"; }
[ -n "$keys" ] || have_ak ||
  die "no SSH key: pass --ssh-key <your .pub file> (or - for stdin). Nothing was changed. Password login stays on until a key is installed"

step packages
# Install only what is missing: a repair rerun must not upgrade openssh/postgres under a live server.
m=$(missing glibc-repo); [ -z "$m" ] || pkg install -y $m
m=$(missing openssh termux-services termux-api postgresql util-linux cloudflared glibc-runner rsync procps nano)
[ -z "$m" ] || { apt-get update; pkg install -y $m; }

step ssh
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
touch "$ak" && chmod 600 "$ak"
# Existing keys are never removed. A file without a final newline must not merge its last key with ours.
[ ! -s "$ak" ] || [ "$(tail -c1 "$ak" | wc -l)" -gt 0 ] || echo >> "$ak"
[ -z "$keys" ] || printf '%s\n' "$keys" | while read -r t b; do
  awk -v t="$t" -v b="$b" '{ for (i = 1; i < NF; i++) if ($i == t && $(i + 1) == b) f = 1 } END { exit !f }' "$ak" ||
    echo "$t $b" >> "$ak"
done
have_ak || die "no key in $ak; refusing to turn off password login"
mkdir -p "$PREFIX/etc/ssh/sshd_config.d"
printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\n' > "$PREFIX/etc/ssh/sshd_config.d/10-key-only.conf"
sshd -t || die "sshd config is invalid"

step postgres
pgdata=$PREFIX/var/lib/postgresql
[ -f "$pgdata/PG_VERSION" ] || initdb -D "$pgdata" -U postgres --auth-local=trust --auth-host=scram-sha-256 >/dev/null

step sites
# Panel Termux makes one runit service per site (site-<name>) from this list; apps.json holds env values, hence 600.
mkdir -p "$HOME/sites"
put_once sites/apps.json "$HOME/sites/apps.json" 600

step cloudflared
cf=$HOME/.cloudflared
mkdir -p "$SVDIR/cloudflared" && put sv/cloudflared/run "$SVDIR/cloudflared/run" 755 && svc_log cloudflared
if [ ! -f "$cf/config.yml" ] && [ -f "$cf/cert.pem" ]; then
  cloudflared tunnel create "$NAME" || die "could not create tunnel $NAME (name already used in the account?)"
  id=$(cloudflared tunnel list -n "$NAME" -o json | grep -o '"id": *"[0-9a-f-]*"' | head -1 | grep -o '[0-9a-f-]\{36\}')
  [ -f "$cf/$id.json" ] || die "credentials for tunnel $NAME ($id) not found in $cf"
  printf 'tunnel: %s\ncredentials-file: %s/%s.json\ningress:\n  - service: http_status:404\n' "$id" "$cf" "$id" > "$cf/config.yml"
fi
[ -f "$cf/config.yml" ] || {
  touch "$SVDIR/cloudflared/down"
  later "tunnel: run 'cloudflared tunnel login' (open the URL, pick the domain), then rerun: sh $here/install.sh $NAME"
}

step boot
mkdir -p "$HOME/bin" "$HOME/.termux/boot"
put bin/ensure-services "$HOME/bin/ensure-services" 755
put .termux/boot/start-services "$HOME/.termux/boot/start-services" 755
# The 15-minute watchdog is panel-watchdog (job 4271, installed by `panel init`). An older install.sh scheduled
# ensure-services as a job; two starters race, so cancel it, but only if the scheduler lists it. No --network flag
# anywhere: `--network none` makes Termux:API crash on every later --pending.
jobs=$(timeout 20 termux-job-scheduler --pending 2>/dev/null || true)
printf '%s\n' "$jobs" | grep 'ensure-services' | grep -o 'Pending Job *[0-9]*' | grep -o '[0-9]*$' | while read -r id; do
  timeout 20 termux-job-scheduler --cancel --job-id "$id" >/dev/null && echo "cancelled old ensure-services job $id"
done
[ -f "$HOME/panel/panel-watchdog" ] ||
  later "nothing restarts runit after Android kills it until Panel Termux (0.7.0+) is installed: run 'panel init' (its watchdog runs every 15 min)"
sh "$HOME/bin/ensure-services" manual
for s in sshd postgres; do sv_on $s; done
[ ! -f "$cf/config.yml" ] || sv_on cloudflared

step docs
put_once home/README.md "$HOME/README.md"
put_once home/CLAUDE.md "$HOME/CLAUDE.md"
ln -sf CLAUDE.md "$HOME/AGENTS.md"
put_once home/sites/README.md "$HOME/sites/README.md"

step check
up="sshd postgres"; [ ! -f "$cf/config.yml" ] || up="$up cloudflared"
sv -w 30 check $up || die "a service is not running; see $LOGDIR/sv/<name>/current"
i=0; until pg_isready -q -h 127.0.0.1; do i=$((i + 1)); [ $i -le 15 ] || die "postgres not accepting connections"; sleep 1; done
echo "server $NAME: $up running"

cat <<EOF

== Android settings (cannot be done from Termux, check once per phone):
  1. Developer options -> "Disable child process restrictions" ON
     (or from a computer: adb shell settings put global settings_enable_monitor_phantom_procs false)
  2. Termux, Termux:Boot, Termux:API, Tailscale: Autostart ON, Battery = No restrictions
  3. Tailscale: Always-on VPN ON
  4. Open the Termux:Boot app once
  Then reboot, unlock once, and from the computer: ssh -p 8022 $(id -un)@<tailscale-ip>
EOF
[ -z "$todo" ] || printf '\n== Still to do:%s\n' "$todo"
