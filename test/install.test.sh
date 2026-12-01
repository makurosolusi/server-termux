#!/bin/sh
# Runs install.sh against stubbed Termux tools in a temp dir: first install, repair rerun, tunnel, pm2 refusal, ssh keys.
# shellcheck disable=SC2015,SC2030,SC2031 # "A && B || fail" is the check idiom here; HOME is set per subshell on purpose
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export PREFIX=$t/usr HOME=$t/home STUB_LOG=$t/calls
mkdir -p "$PREFIX/bin" "$PREFIX/share/termux-services" "$HOME" "$t/installed"
# What the openssh/postgresql/cloudflared packages ship: service dirs that start disabled.
for s in sshd postgres cloudflared; do mkdir -p "$PREFIX/var/service/$s" && touch "$PREFIX/var/service/$s/down"; done
kg=$t/k1; ssh-keygen -q -t ed25519 -N '' -C test@host -f "$kg" # test-only key
uuid=11111111-2222-3333-4444-555555555555

stub() { printf '#!/bin/sh\n%s\n' "$2" > "$PREFIX/bin/$1"; chmod 755 "$PREFIX/bin/$1"; }
stub dpkg "[ -f $t/installed/\$2 ]"
stub pkg "echo \"pkg \$*\" >> \$STUB_LOG; shift 2; for p; do touch $t/installed/\$p; done"
stub apt-get ':'
stub sv "case \$1 in status) [ -d \"\$SVDIR/\$2\" ] && echo \"run: \$2\";; -w) echo \"sv \$*\" >> \$STUB_LOG;; esac"
stub initdb "mkdir -p \"\$2\" && touch \"\$2/PG_VERSION\""
stub pm2 "echo \"pm2 \$*\" >> \$STUB_LOG"
stub termux-job-scheduler "echo \"jobs \$*\" >> \$STUB_LOG; [ \"\$1\" != --pending ] || cat \${STUB_LOG%calls}pending 2>/dev/null; :"
stub service-daemon "echo service-daemon >> \$STUB_LOG"
stub cloudflared "case \$2 in create) echo '{}' > \$HOME/.cloudflared/$uuid.json;; list) echo '[{\"id\":\"$uuid\",\"name\":\"x\"}]';; esac"
stub timeout 'shift; exec "$@"'
for c in sshd npm pg_isready termux-wake-lock; do stub $c ':'; done
export PATH=$PREFIX/bin:$PATH

fail() { echo "FAIL: $*" >&2; exit 1; }
run() { sh "$repo/install.sh" "$@" > "$t/out" 2>&1 || { rc=$?; cat "$t/out"; fail "install.sh $* exited $rc"; }; }

# 1. bad name is refused
sh "$repo/install.sh" 'Bad Name' >/dev/null 2>&1 && fail "bad NAME accepted"

# 2. first install, no cloudflared login yet
run srv1 --ssh-key "$kg.pub"
sv=$PREFIX/var/service
[ -x "$HOME/bin/ensure-services" ] && [ -x "$HOME/.termux/boot/start-services" ] || fail "boot scripts"
[ ! -e "$sv/pm2" ] && [ ! -e "$HOME/sites/ecosystem.config.js" ] && [ ! -e "$HOME/.pm2" ] || fail "pm2 leftovers installed"
[ "$(cat "$HOME/sites/apps.json")" = '[]' ] || fail "apps.json not []"
[ "$(stat -f %Lp "$HOME/sites/apps.json" 2>/dev/null || stat -c %a "$HOME/sites/apps.json")" = 600 ] || fail "apps.json not 600"
grep -q 'util-linux' "$STUB_LOG" && ! grep -q 'nodejs' "$STUB_LOG" || fail "packages (want util-linux, no nodejs-lts)"
grep -q 'jobs --job-id 1 ' "$STUB_LOG" && fail "installer schedules a job"
grep -q 'jobs --cancel' "$STUB_LOG" && fail "cancelled a job that was not listed"
grep -q 'panel init' "$t/out" || fail "panel watchdog todo not printed"
grep -q service-daemon "$STUB_LOG" || fail "runit not started on a phone without runsvdir"
[ -f "$sv/cloudflared/down" ] || fail "cloudflared must stay down without a tunnel"
grep -q 'cloudflared tunnel login' "$t/out" || fail "tunnel todo not printed"
grep -q 'PasswordAuthentication no' "$PREFIX/etc/ssh/sshd_config.d/10-key-only.conf" || fail "key-only"
[ "$(grep -c . "$HOME/.ssh/authorized_keys")" = 1 ] || fail "authorized_keys"
grep -q 'srv1' "$HOME/README.md" && ! grep -rq '@NAME@' "$HOME/README.md" "$HOME/CLAUDE.md" "$HOME/sites/README.md" || fail "docs NAME"
[ -L "$HOME/AGENTS.md" ] || fail "AGENTS.md link"
grep -q 'sv -w 30 check sshd postgres$' "$STUB_LOG" || fail "check"
grep -qE 'pm2|nodejs' "$STUB_LOG" && fail "pm2 or node touched"

# 3. repair rerun: nothing reinstalled, user edits kept, no duplicate key
echo edited > "$HOME/README.md"
echo '[{"name":"panel-site"}]' > "$HOME/sites/apps.json"
: > "$STUB_LOG"
run srv1
grep -q '^pkg' "$STUB_LOG" && fail "rerun reinstalled packages"
[ "$(cat "$HOME/README.md")" = edited ] || fail "user files overwritten"
[ "$(cat "$HOME/sites/apps.json")" = '[{"name":"panel-site"}]' ] || fail "apps.json overwritten"
[ "$(grep -c . "$HOME/.ssh/authorized_keys")" = 1 ] || fail "key duplicated"

# 4. after `cloudflared tunnel login`: tunnel created, config by UUID, service enabled
touch "$HOME/.cloudflared/cert.pem" 2>/dev/null || { mkdir -p "$HOME/.cloudflared"; touch "$HOME/.cloudflared/cert.pem"; }
run srv1
grep -q "^tunnel: $uuid\$" "$HOME/.cloudflared/config.yml" || fail "config.yml tunnel"
grep -q 'http_status:404' "$HOME/.cloudflared/config.yml" || fail "config.yml ingress"
[ ! -f "$sv/cloudflared/down" ] || fail "cloudflared still down"
grep -q 'check sshd postgres cloudflared' "$STUB_LOG" || fail "cloudflared not checked"

# 5. an old ensure-services job is cancelled, and only when the scheduler lists it
printf 'Pending Job 1: JobInfo{ script=%s/bin/ensure-services }\nPending Job 4271: JobInfo{ script=%s/panel/panel-watchdog }\n' "$HOME" "$HOME" > "$t/pending"
: > "$STUB_LOG"; run srv1
grep -qx 'jobs --cancel --job-id 1' "$STUB_LOG" || fail "listed ensure-services job not cancelled"
[ "$(grep -c 'jobs --cancel' "$STUB_LOG")" = 1 ] || fail "cancelled a job that is not ensure-services"
rm "$t/pending"

# 6. ensure-services starts runsvdir only when none is alive (paths rewritten into the temp dir)
es=$t/es; sed "s|/data/data/com.termux/files|$t/tf|g" "$repo/files/bin/ensure-services" > "$es"
mkdir -p "$t/tf/home/.termux" "$t/tf/usr/var/service/sshd" "$t/proc/7"
: > "$STUB_LOG"; PROC=$t/proc sh "$es" job
grep -q service-daemon "$STUB_LOG" || fail "ensure-services did not start runit with no runsvdir"
# argv0's basename must be runsvdir: bare, full path, or a -P process title; a later argument that
# merely says runsvdir does not count.
alive() { printf "$1" > "$t/proc/7/cmdline"; : > "$STUB_LOG"; PROC=$t/proc sh "$es" job; grep -q service-daemon "$STUB_LOG" && echo started || echo skipped; }
want() { got=$(alive "$1"); [ "$got" = "$2" ] || fail "ensure-services with cmdline '$3': $got, want $2"; }
want 'runsvdir\0-P\0/x/var/service\0' skipped "bare"
want '/data/data/com.termux/files/usr/bin/runsvdir\0/data/data/com.termux/files/usr/var/service\0' skipped "full path"
want 'runsvdir -P /x/var/service log: ...' skipped "-P process title"
want 'tail\0-f\0/x/runsvdir\0' started "mention only"
want '/bin/sh\0-c\0runsvdir\0' started "mention only (sh -c)"
want '' started "none"

# 6b. SSH keys: only from --ssh-key or the phone's own authorized_keys, validated before any change
[ ! -e "$repo/authorized_keys" ] && grep -qx authorized_keys "$repo/.gitignore" || fail "repo ships authorized_keys"
conf=$PREFIX/etc/ssh/sshd_config.d/10-key-only.conf
kdir=$t/keys; mkdir -p "$kdir"
for n in a b; do ssh-keygen -q -t ed25519 -N '' -C "me@laptop-$n" -f "$kdir/$n"; done
ssh-keygen -q -t rsa -b 2048 -N '' -C rsa@x -f "$kdir/r"
b64() { awk '{ print $2 }' "$kdir/$1.pub"; }
# try HOMEDIR args...: install.sh with a fresh HOME; rc in $rc, HOME untouched elsewhere.
try() { h=$t/$1; shift; mkdir -p "$h"; rm -f "$conf"; : > "$STUB_LOG"; rc=0; (HOME=$h; export HOME; sh "$repo/install.sh" "$@" > "$t/out" 2>&1) || rc=$?; }
untouched() { [ -z "$(ls -A "$t/$1")" ] && [ ! -e "$conf" ] && [ ! -s "$STUB_LOG" ] || fail "$2: something was changed"; }
mode() { stat -f %Lp "$1" 2>/dev/null || stat -c %a "$1"; }

# no key and no flag: stop before any change, password login untouched
try nk srv3; [ $rc = 1 ] && grep -q -- '--ssh-key' "$t/out" || fail "no key: rc=$rc"
untouched nk "no key"
printf '# only a comment\n\n' > "$t/nk/.ssh.tmp"; mkdir "$t/nk/.ssh"; mv "$t/nk/.ssh.tmp" "$t/nk/.ssh/authorized_keys"
try nk srv3; [ $rc = 1 ] && [ ! -e "$conf" ] && [ ! -s "$STUB_LOG" ] || fail "comment-only authorized_keys counts as a key"
# unknown arguments: usage, exit 2, nothing changed
for bad in "srv3 --bogus" "srv3 extra" "--ssh-key" "srv3 --ssh-key" "srv3 --ssh-key $kdir/a.pub --ssh-key $kdir/b.pub" ""; do
  rm -rf "$t/ua"; try ua $bad; [ $rc = 2 ] && grep -q usage "$t/out" || fail "args '$bad': rc=$rc"; untouched ua "args '$bad'"
done
# not a public key: private key, options prefix, other text, unknown type, short base64, missing file
printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\nPRIVATEBODYPRIVATEBODYPRIVATEBODY\n-----END OPENSSH PRIVATE KEY-----\n' > "$kdir/priv"
printf 'command="rm -rf /" %s\n' "$(cat "$kdir/a.pub")" > "$kdir/opts"
printf 'hello world this is not a key\n' > "$kdir/text"
printf 'ssh-foo %s\n' "$(b64 a)" > "$kdir/type"
printf 'ssh-ed25519 AAAA\n' > "$kdir/short"
{ cat "$kdir/b.pub"; echo 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIbadbadbadbadbadbadbadbadbadbadbadbadbad x'; } > "$kdir/mixed"
printf 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIbadbadbadbadbadbadbadbadbadbadbadbadbad x\n' > "$kdir/fake"
for f in priv opts text type short mixed fake nosuchfile; do
  rm -rf "$t/bk"; try bk srv3 --ssh-key "$kdir/$f"; [ $rc = 1 ] || fail "bad key file $f accepted (rc=$rc)"
  untouched bk "bad key file $f"
  ! grep -q 'PRIVATEBODY\|rm -rf' "$t/out" && ! grep -qF "$(b64 a)" "$t/out" || fail "bad key file $f: key text printed"
done
# valid key from a file: added, only type and fingerprint printed, comment dropped, modes 700/600
rm -rf "$t/ok"; { echo '# my keys'; echo; cat "$kdir/a.pub"; } > "$kdir/one"
try ok srv3 --ssh-key "$kdir/one"; [ $rc = 0 ] || { cat "$t/out"; fail "valid key rejected"; }
grep -q 'SHA256:' "$t/out" && ! grep -qF "$(b64 a)" "$t/out" && ! grep -q 'laptop-a' "$t/out" || fail "output must show fingerprint only"
ak=$t/ok/.ssh/authorized_keys
[ "$(grep -c . "$ak")" = 1 ] && grep -qF "$(b64 a)" "$ak" && ! grep -q 'laptop-a' "$ak" || fail "key not stored as TYPE BASE64"
[ "$(mode "$t/ok/.ssh")" = 700 ] && [ "$(mode "$ak")" = 600 ] || fail "ssh dir/file modes"
grep -q 'PasswordAuthentication no' "$conf" || fail "no key-only config after a key was added"
# repair rerun with no flag, and the same key again (other comment, CRLF line ending): no duplicate
try ok srv3; [ $rc = 0 ] && [ "$(grep -c . "$ak")" = 1 ] || fail "repair rerun without flag"
printf '%s other-comment\r\n' "$(awk '{ print $1, $2 }' "$kdir/a.pub")" > "$kdir/dup"
try ok srv3 --ssh-key "$kdir/dup"; [ $rc = 0 ] && [ "$(grep -c . "$ak")" = 1 ] || fail "key duplicated"
# stdin, several keys in one file (rsa too)
rm -rf "$t/in"; cat "$kdir/b.pub" "$kdir/r.pub" | { try in srv3 --ssh-key -; [ $rc = 0 ] || fail "stdin key rejected"; }
[ "$(grep -c . "$t/in/.ssh/authorized_keys")" = 2 ] || fail "two keys from stdin"
# existing keys are kept, even one whose file has no final newline, and the new key goes on its own line
rm -rf "$t/ex"; mkdir -p "$t/ex/.ssh"; printf 'from="10.0.0.1" ssh-ed25519 OLDKEYOLDKEYOLDKEYOLDKEY legacy\nssh-ed25519 OLDTWOOLDTWOOLDTWOOLDTWO nonl' > "$t/ex/.ssh/authorized_keys"
try ex srv3 --ssh-key "$kdir/a.pub"; [ $rc = 0 ] || fail "install over existing keys"
ak=$t/ex/.ssh/authorized_keys
[ "$(grep -c . "$ak")" = 3 ] && grep -qx 'from="10.0.0.1" ssh-ed25519 OLDKEYOLDKEYOLDKEYOLDKEY legacy' "$ak" &&
  grep -qx 'ssh-ed25519 OLDTWOOLDTWOOLDTWOOLDTWO nonl' "$ak" && grep -qx "$(awk '{ print $1, $2 }' "$kdir/a.pub")" "$ak" || fail "existing keys lost or merged"
# existing keys alone are enough (no flag), and no key is added
rm -rf "$t/ex2"; mkdir -p "$t/ex2/.ssh"; cp "$ak" "$t/ex2/.ssh/"
try ex2 srv3; [ $rc = 0 ] && [ "$(grep -c . "$t/ex2/.ssh/authorized_keys")" = 3 ] || fail "existing keys without flag"
rm -rf "$t/nk" "$t/ua" "$t/bk" "$t/ok" "$t/in" "$t/ex" "$t/ex2"

# 7. a phone still running pm2 is refused before any change; a pm2 folder with `down` is fine
t2=$t/p2; mkdir -p "$t2"
mv "$PREFIX" "$t/usr.keep"; mv "$HOME" "$t/home.keep"
mkdir -p "$PREFIX/bin" "$PREFIX/var/service/pm2" "$PREFIX/var/service/sshd" "$PREFIX/var/service/postgres" "$HOME"; cp "$t/usr.keep/bin/"* "$PREFIX/bin/"
: > "$STUB_LOG"
sh "$repo/install.sh" srv2 > "$t/out" 2>&1 && fail "pm2 phone accepted"
grep -q 'panel move-sites' "$t/out" || fail "refusal does not point to panel move-sites"
[ ! -s "$STUB_LOG" ] && [ -z "$(ls -A "$HOME")" ] || fail "refusal changed something"
touch "$PREFIX/var/service/pm2/down"; run srv2 --ssh-key "$kg.pub"
[ -f "$HOME/sites/apps.json" ] || fail "install refused with pm2 down"

echo "install.test: all passed"
