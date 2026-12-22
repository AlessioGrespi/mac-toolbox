#!/bin/bash
# Tests for netgate + when-online. No real launchctl, no network, nothing outside a temp dir.
#   /bin/bash tests/test_netgate.sh

ROOT=$(cd "$(dirname "$0")/.." && pwd)
NG="$ROOT/netgate/netgate"
WO="$ROOT/netgate/when-online"

T=$(mktemp -d "${TMPDIR:-/tmp}/netgate-test.XXXXXX")
trap 'rm -rf "$T"' EXIT

export NETGATE_AGENTS_DIR="$T/agents"
export NETGATE_HOME_CONF="$T/conf"
export NETGATE_LOG="$T/netgate.log"
export NETGATE_LAUNCHCTL="$T/launchctl"
export NETGATE_CAPTIVE_URL="file:///nonexistent/netgate-test"   # never touch the network
export STUB_LOG="$T/launchctl.calls"
export STUB_RUNNING=""          # labels the stub reports as "state = running"
mkdir -p "$NETGATE_AGENTS_DIR"

cat > "$NETGATE_LAUNCHCTL" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB_LOG"
if [ "$1" = print ]; then
  echo "${2} = {"
  case " $STUB_RUNNING " in *" ${2##*/} "*) echo "	state = running" ;; *) echo "	state = not running" ;; esac
  echo "}"
fi
exit 0
EOF
chmod +x "$NETGATE_LAUNCHCTL"

pass=0 fail=0
ok()   { pass=$((pass + 1)); echo "ok   - $1"; }
bad()  { fail=$((fail + 1)); echo "FAIL - $1"; }
check() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }

# Canonical JSON (keys sorted) so dict key order from plutil rewrites does not matter.
canon() {
  plutil -convert json -o "$T/canon.json" "$1" || return 1
  osascript -l JavaScript -e '
    function sortv(v) {
      if (Array.isArray(v)) return v.map(sortv);
      if (v && typeof v === "object") { var o = {}; Object.keys(v).sort().forEach(function (k) { o[k] = sortv(v[k]); }); return o; }
      return v;
    }
    function run(argv) {
      var s = $.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSUTF8StringEncoding, null).js;
      return JSON.stringify(sortv(JSON.parse(s)));
    }' "$T/canon.json"
}
args_json() { plutil -extract ProgramArguments json -o - "$1"; }

# ---- sample plists ----------------------------------------------------------
cat > "$NETGATE_AGENTS_DIR/test.interval.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>test.interval</string>
	<key>ProgramArguments</key>
	<array><string>/Users/x/.local/bin/site-sync</string><string>arg with spaces</string></array>
	<key>StartInterval</key><integer>900</integer>
	<key>RunAtLoad</key><true/>
	<key>StandardOutPath</key><string>/tmp/x.log</string>
</dict>
</plist>
EOF
cat > "$NETGATE_AGENTS_DIR/test.calendar.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>test.calendar</string>
	<key>ProgramArguments</key>
	<array><string>/bin/bash</string><string>/Users/x/run.sh</string><string>builder</string></array>
	<key>StartCalendarInterval</key>
	<array><dict><key>Hour</key><integer>7</integer><key>Minute</key><integer>15</integer></dict></array>
	<key>EnvironmentVariables</key><dict><key>PATH</key><string>/usr/bin:/bin</string></dict>
</dict>
</plist>
EOF
cat > "$NETGATE_AGENTS_DIR/test.keepalive.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>test.keepalive</string>
	<key>ProgramArguments</key><array><string>/usr/local/bin/gateway</string></array>
	<key>KeepAlive</key><true/>
	<key>RunAtLoad</key><true/>
</dict>
</plist>
EOF
mkdir -p "$T/orig"
for l in interval calendar keepalive; do
  cp "$NETGATE_AGENTS_DIR/test.$l.plist" "$T/orig/"
  canon "$NETGATE_AGENTS_DIR/test.$l.plist" > "$T/orig/test.$l.json"
done

echo "# no labels anywhere"
for c in install uninstall status labels; do
  out=$("$NG" $c 2>&1); rc=$?
  check "$c without labels: exit 3 and says where to list them" sh -c "[ $rc -eq 3 ] && echo '$out' | grep -q 'no jobs.*conf/labels'"
done
printf '# comment\ntest.missing\n' > "$T/labels"; mkdir -p "$NETGATE_HOME_CONF"; mv "$T/labels" "$NETGATE_HOME_CONF/labels"
check "labels file is used" [ "$("$NG" labels)" = test.missing ]
rm "$NETGATE_HOME_CONF/labels"

echo "# install"
out=$("$NG" install test.interval test.calendar test.keepalive 2>&1); rc=$?
check "install exits non-zero because KeepAlive was refused" [ $rc -ne 0 ]
check "install output names the KeepAlive refusal" grep -q 'test.keepalive: KeepAlive' <<<"$out"
check "KeepAlive plist untouched" cmp -s "$NETGATE_AGENTS_DIR/test.keepalive.plist" "$T/orig/test.keepalive.plist"
check "no backup for the KeepAlive job" [ ! -f "$NETGATE_HOME_CONF/backups/test.keepalive.plist" ]

for l in interval calendar; do
  check "test.$l lints after install" plutil -lint -s "$NETGATE_AGENTS_DIR/test.$l.plist"
  check "test.$l backed up" cmp -s "$NETGATE_HOME_CONF/backups/test.$l.plist" "$T/orig/test.$l.plist"
done
exp_i='["'"$WO"'","--label","test.interval","--","/Users/x/.local/bin/site-sync","arg with spaces"]'
got_i=$(args_json "$NETGATE_AGENTS_DIR/test.interval.plist" | sed 's#\\/#/#g')
check "interval job wrapped without --catchup" [ "$got_i" = "$exp_i" ]
got_c=$(args_json "$NETGATE_AGENTS_DIR/test.calendar.plist" | sed 's#\\/#/#g')
case "$got_c" in *'"--label","test.calendar","--catchup","--","/bin/bash","/Users/x/run.sh","builder"]') r=0 ;; *) r=1 ;; esac
check "calendar job wrapped with --catchup" [ $r -eq 0 ]
check "other keys preserved (EnvironmentVariables)" [ "$(plutil -extract EnvironmentVariables.PATH raw -o - "$NETGATE_AGENTS_DIR/test.calendar.plist")" = "/usr/bin:/bin" ]
check "reload did bootout + bootstrap" grep -q "^bootstrap gui/$(id -u) $NETGATE_AGENTS_DIR/test.interval.plist" "$STUB_LOG"
check "KeepAlive job never reloaded" sh -c "! grep -q test.keepalive '$STUB_LOG'"

echo "# idempotent second install"
cp "$NETGATE_AGENTS_DIR/test.interval.plist" "$T/after1.interval"
cp "$NETGATE_AGENTS_DIR/test.calendar.plist" "$T/after1.calendar"
: > "$STUB_LOG"
out=$("$NG" install test.interval test.calendar 2>&1); rc=$?
check "second install exits 0" [ $rc -eq 0 ]
check "second install says already wrapped" [ "$(grep -c 'already wrapped' <<<"$out")" -eq 2 ]
check "interval plist unchanged by second install" cmp -s "$T/after1.interval" "$NETGATE_AGENTS_DIR/test.interval.plist"
check "calendar plist unchanged by second install" cmp -s "$T/after1.calendar" "$NETGATE_AGENTS_DIR/test.calendar.plist"
check "second install did not reload anything" sh -c "! grep -q boot '$STUB_LOG'"

echo "# status"
out=$("$NG" status test.interval test.calendar test.missing)
check "status: interval wrapped, every 15m" grep -Eq '^test.interval +yes +every 15m' <<<"$out"
check "status: calendar wrapped, at 07:15" grep -Eq '^test.calendar +yes +at 07:15' <<<"$out"
check "status: missing plist reported" grep -q 'test.missing.*no plist' <<<"$out"

check "wrapped jobs are found without labels" [ "$("$NG" labels | tr '\n' ' ')" = "test.calendar test.interval " ]

echo "# running job is not reloaded"
: > "$STUB_LOG"
out=$(STUB_RUNNING="test.interval" "$NG" uninstall test.interval 2>&1)
check "running job: says not reloaded" grep -q 'running now, not reloaded' <<<"$out"
check "running job: no bootout/bootstrap" sh -c "! grep -q boot '$STUB_LOG'"

echo "# uninstall round-trip"
"$NG" uninstall test.calendar >/dev/null 2>&1
for l in interval calendar; do
  check "test.$l lints after uninstall" plutil -lint -s "$NETGATE_AGENTS_DIR/test.$l.plist"
  check "test.$l round-trips exactly (canonical JSON)" [ "$(canon "$NETGATE_AGENTS_DIR/test.$l.plist")" = "$(cat "$T/orig/test.$l.json")" ]
done
out=$("$NG" uninstall test.interval 2>&1)
check "second uninstall says not wrapped" grep -q 'not wrapped' <<<"$out"

echo "# when-online offline"
rm -rf "$NETGATE_HOME_CONF/pending"; : > "$NETGATE_LOG"
marker="$T/ran"
NETGATE_FORCE=offline "$WO" --label job.a -- /usr/bin/touch "$marker"; rc=$?
check "offline: exits 0" [ $rc -eq 0 ]
check "offline: command not run" [ ! -e "$marker" ]
check "offline: skip logged" grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{8} skipped job.a: ' "$NETGATE_LOG"
check "offline without --catchup: no pending marker" [ ! -e "$NETGATE_HOME_CONF/pending/job.a" ]
out=$(NETGATE_FORCE=offline "$WO" --label job.b --catchup -- /usr/bin/touch "$marker" 2>&1)
check "offline: silent" [ -z "$out" ]
check "offline with --catchup: pending marker created" [ -f "$NETGATE_HOME_CONF/pending/job.b" ]
check "offline with --catchup: command not run" [ ! -e "$marker" ]

echo "# status.d row"
row=$(/bin/bash "$ROOT/status.d/netgate.sh")
check "status row shows 2 skips and 1 waiting" [ "$row" = "s=netgate|info|⏸ netgate: skipped 2 runs offline in the last 24 h (1 waiting to catch up)|netgate-status" ]
row=$(NETGATE_LOG="$T/none.log" NETGATE_HOME_CONF="$T/none" /bin/bash "$ROOT/status.d/netgate.sh")
check "status row empty when nothing skipped" [ -z "$row" ]

echo "# catchup"
: > "$STUB_LOG"
NETGATE_FORCE=offline "$NG" catchup
check "catchup offline: marker kept, no kickstart" sh -c "[ -f '$NETGATE_HOME_CONF/pending/job.b' ] && ! grep -q kickstart '$STUB_LOG'"
NETGATE_FORCE=online "$NG" catchup
check "catchup online: kickstarted" grep -q "^kickstart gui/$(id -u)/job.b$" "$STUB_LOG"
check "catchup online: marker removed" [ ! -e "$NETGATE_HOME_CONF/pending/job.b" ]
check "catchup online: logged" grep -q 'caught up job.b' "$NETGATE_LOG"

echo "# when-online online"
cat > "$T/argv.sh" <<'EOF'
#!/bin/bash
for a in "$@"; do printf '[%s]\n' "$a"; done
EOF
chmod +x "$T/argv.sh"
touch "$NETGATE_HOME_CONF/pending/job.c"
out=$(NETGATE_FORCE=online "$WO" --label job.c --catchup -- "$T/argv.sh" "a b" "" '$HOME' "--label" "x  y"); rc=$?
exp=$(printf '[a b]\n[]\n[$HOME]\n[--label]\n[x  y]')
check "online: exit status of the command" [ $rc -eq 0 ]
check "online: args passed through intact" [ "$out" = "$exp" ]
check "online: clears a stale pending marker" [ ! -e "$NETGATE_HOME_CONF/pending/job.c" ]
NETGATE_FORCE=online "$WO" --label job.d -- /bin/sh -c 'exit 7'; rc=$?
check "online: command's exit code propagates" [ $rc -eq 7 ]
NETGATE_FORCE=online "$WO" --label job.e >/dev/null 2>&1; rc=$?
check "usage error without a command" [ $rc -eq 2 ]

echo "# hotspot (real check path, gateway list forced to the current gateway)"
gw=$(/sbin/route -n get default 2>/dev/null | awk '/gateway:/{print $2; exit}')
if [ -n "$gw" ]; then
  echo "HOTSPOT_GATEWAYS=\"$gw\"" > "$NETGATE_HOME_CONF/config"
  why=$("$WO" --check --label job.h); rc=$?
  check "hotspot gateway: offline" sh -c "[ $rc -eq 1 ] && echo '$why' | grep -q 'iPhone hotspot'"
  echo "job.h" > "$NETGATE_HOME_CONF/hotspot-ok"
  why=$("$WO" --check --label job.h)
  check "hotspot-ok label: not refused for hotspot" sh -c "! echo '$why' | grep -q 'iPhone hotspot'"
  rm -f "$NETGATE_HOME_CONF/config" "$NETGATE_HOME_CONF/hotspot-ok"
else
  echo "skip - no default route here, hotspot test skipped"
fi

echo
echo "$pass passed, $fail failed"
[ $fail -eq 0 ]
