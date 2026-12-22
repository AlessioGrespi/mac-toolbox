#!/bin/bash
# Tests for the hotspot guard. No root needed; touches no pf state (pfctl -n only parses).
#   bash tests/test_hotspot.sh
# Needs network for the domain lookups to return anything (works offline too, with fewer IPs).
set -u
export LC_ALL=C
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GUARD="$ROOT/hotspot/hotspot-guard"
ACTION="$ROOT/actions/7 📶 Hotspot Guard/10-hotspot.sh"
STATUS="$ROOT/status.d/hotspot.sh"
BASH32=/bin/bash          # macOS bash 3.2, what launchd and the app use

PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "ok   $*"; }
bad()  { FAIL=$((FAIL + 1)); echo "FAIL $*"; }
check() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }

TMP=$(mktemp -d /tmp/test_hotspot.XXXXXX)
trap '[ -n "${KEEP:-}" ] || rm -rf "$TMP"' EXIT

pf_parses() {   # pfctl -n prints a warning about -f; only the exit code matters
  local out; out=$(pfctl -nf "$1" 2>&1); local rc=$?
  [ $rc -eq 0 ] || printf '%s\n' "$out" | grep -v -e 'Use of -f' -e 'present in the main' -e 'See /etc/pf.conf' -e '^$' | sed 's/^/     /'
  return $rc
}

# Every generated line must have one of these shapes (no user text can sneak in).
RE_RULE='^(# toolbox hotspot guard \(generated\); groups: [a-z0-9,-]*|table <tb_allow> persist( \{ [0-9A-Fa-f.:/, ]+ \})?|pass out quick (on [a-z0-9]+ )?(proto \{ udp tcp \} |proto (tcp|udp) |inet6 proto (udp|icmp6) )?(to any port [0-9]+(:[0-9]+)?|to \([a-z0-9]+:network\)|to [0-9A-Fa-f.:]+|to <tb_allow>|all)|pass out quick (on [a-z0-9]+ )?proto tcp user nobody|pass out quick on lo0 all|block return out quick (on [a-z0-9]+ )?all)$'
rules_shaped() { local l; while IFS= read -r l; do [[ $l =~ $RE_RULE ]] || { echo "     bad line: $l"; return 1; }; done < "$1"; }

# ---- (a) syntax ------------------------------------------------------------
echo "# (a) bash -n"
for f in "$GUARD" "$ROOT/hotspot/install-guard.sh" "$ROOT/hotspot/uninstall-guard.sh" "$ACTION" "$STATUS" "$0"; do
  check "bash -n $(basename "$f")" $BASH32 -n "$f"
done
check "plist template lints" plutil -lint -s "$ROOT/hotspot/com.alessio.toolbox.hotspot.plist"
check "proxy plist template lints" plutil -lint -s "$ROOT/hotspot/com.alessio.toolbox.hotspot-proxy.plist"
check "proxy compiles" /usr/bin/python3 -I -c 'import sys; compile(open(sys.argv[1]).read(), "p", "exec")' "$ROOT/hotspot/hotspot-proxy"
check "no bash 4 features (declare -A, mapfile, \${x,,})" \
  sh -c '! grep -nE "declare -A|local -A|mapfile|readarray|\\$\\{[A-Za-z_]+(,,|\\^\\^)\\}" "$@"' _ \
  "$GUARD" "$ROOT/hotspot/install-guard.sh" "$ROOT/hotspot/uninstall-guard.sh" "$ACTION" "$STATUS"

# ---- (b) generated rules parse ---------------------------------------------
echo "# (b) --print-rules + pfctl -nf"
H1="$TMP/home1"; mkdir -p "$H1/.toolbox/hotspot"
cp "$ROOT/hotspot/groups.conf" "$H1/.toolbox/hotspot/groups.conf"
printf 'claude\ngithub\nemail\nwhatsapp\napple\nmysites\nnot-a-group\n' > "$H1/.toolbox/hotspot/allowed"
printf '# my sites\nexample.com\n' > "$H1/.toolbox/hotspot/sites"

HOTSPOT_GUARD_IFACE=en0 HOTSPOT_GUARD_GATEWAY=172.20.10.1 $BASH32 "$GUARD" --print-rules "$H1" > "$TMP/r1" 2> "$TMP/r1.err"
check "print-rules exits 0" test $? -eq 0
check "rules parse with pfctl -nf (iface en0)" pf_parses "$TMP/r1"
check "rules have the expected shapes" rules_shaped "$TMP/r1"
check "enabled groups listed (unknown id dropped)" grep -q '^# .*groups: claude,whatsapp,apple,email,github,mysites$' "$TMP/r1"
check "Anthropic + Apple CIDRs in table" sh -c 'grep "^table" "$1" | grep -q "160.79.104.0/23" && grep "^table" "$1" | grep -q "17.0.0.0/8"' _ "$TMP/r1"
check "email ports passed" sh -c 'grep -q "proto tcp to any port 993$" "$1" && grep -q "proto tcp to any port 587$" "$1"' _ "$TMP/r1"
check "DNS/DHCP/NTP/mDNS always passed" sh -c 'grep -q "port 53$" "$1" && grep -q "port 67:68$" "$1" && grep -q "port 123$" "$1" && grep -q "port 5353$" "$1"' _ "$TMP/r1"
check "gateway subnet passed" grep -q '^pass out quick on en0 to (en0:network)$' "$TMP/r1"
check "block rule is last" sh -c '[ "$(tail -1 "$1")" = "block return out quick on en0 all" ]' _ "$TMP/r1"
check "allowed pass before block" sh -c 'awk "/to <tb_allow>/{a=NR} /^block/{b=NR} END{exit !(a && b && a<b)}" "$1"' _ "$TMP/r1"

check "proxy user passed before block" sh -c 'awk "/user nobody/{a=NR} /^block/{b=NR} END{exit !(a && b && a<b)}" "$1"' _ "$TMP/r1"

# Apps: app: entries go to the proxy policy (never into pf); bad tokens are dropped.
printf 'safari\nchrome\nhermes\nhermes-llm\nemail\nbadapp\n' > "$H1/.toolbox/hotspot/allowed"
cp "$ROOT/hotspot/groups.conf" "$TMP/g.bak"
printf '%s\n' 'badapp|Bad|off|app:$(reboot) app:a;b app:x app:/ok.app/' >> "$H1/.toolbox/hotspot/groups.conf"
HOTSPOT_GUARD_POLICY_OUT="$TMP/policy" HOTSPOT_GUARD_IFACE=en0 HOTSPOT_GUARD_GATEWAY=172.20.10.1 \
  $BASH32 "$GUARD" --print-rules "$H1" > "$TMP/r4" 2> "$TMP/r4.err"
check "apps: rules still parse" pf_parses "$TMP/r4"
check "apps: no app token reaches pf" sh -c '! grep -v "^#" "$1" | grep -Eq "app:|Safari|reboot"' _ "$TMP/r4"
check "apps: policy lists Safari, Chrome, Hermes" sh -c 'grep -qx "app /Safari.app/" "$1" && grep -qx "app /GoogleChrome.app/" "$1" && grep -qx "app /.hermes/" "$1"' _ "$TMP/policy"
check "apps: hermes-llm domains in policy" grep -qx 'domain openrouter.ai' "$TMP/policy"
check "apps: email ports in policy as tcp ports" grep -qx 'port 993' "$TMP/policy"
check "apps: valid token from a custom group kept" grep -qx 'app /ok.app/' "$TMP/policy"
check "apps: bad tokens dropped" sh -c '! grep -Eq "reboot|a;b|^app x$" "$1"' _ "$TMP/policy"
check "apps: every policy line has a known shape" sh -c '! grep -vE "^(# written by hotspot-guard; groups: [a-z0-9,-]*|app [A-Za-z0-9._/+-]+|domain [A-Za-z0-9.-]+|cidr [0-9A-Fa-f.:/]+|port [0-9]+(-[0-9]+)?)$" "$1"' _ "$TMP/policy"
cp "$TMP/g.bak" "$H1/.toolbox/hotspot/groups.conf"

# No interface (offline, force mode): no "on", loopback stays open.
: > "$H1/.toolbox/hotspot/allowed"
HOTSPOT_GUARD_IFACE=none0- HOTSPOT_GUARD_GATEWAY=bogus $BASH32 "$GUARD" --print-rules "$H1" > "$TMP/r2" 2>/dev/null
check "empty allowed set parses (no iface)" pf_parses "$TMP/r2"
check "empty set: table has no addresses" grep -qx 'table <tb_allow> persist' "$TMP/r2"
check "no iface: lo0 passed, block on all" sh -c 'grep -qx "pass out quick on lo0 all" "$1" && grep -qx "block return out quick all" "$1"' _ "$TMP/r2"

# The real default route (whatever this Mac is on now).
printf 'web\nssh\ngoogle\n' > "$H1/.toolbox/hotspot/allowed"
$BASH32 "$GUARD" --print-rules "$H1" > "$TMP/r3" 2>/dev/null
check "rules parse with the current default route" pf_parses "$TMP/r3"
check "port range udp 19302:19309" grep -q 'proto udp to any port 19302:19309$' "$TMP/r3"

# ---- (c) injection attempts are dropped -------------------------------------
echo "# (c) sanitising"
H2="$TMP/home2"; mkdir -p "$H2/.toolbox/hotspot"
cat > "$H2/.toolbox/hotspot/groups.conf" <<'EOF'
evil|Evil; pass all|on|evil.com; pass all
inj|Injected|on|1.2.3.4 } pass out all 10.0.0.0/8 999.1.1.1 1.2.3.4/33 ::1::2 12345::1 fe80::1/129
ports|Ports|on|tcp:22 tcp:0 tcp:70000 udp:10-5 tcp:22;pass tcp:8000-8010 icmp:1 udp:53
Bad Id|Bad|on|9.9.9.9
bad$(id)|Bad2|on|8.8.8.8
dup|Dup first|on|5.5.5.5
dup|Dup second|on|6.6.6.6
mysites|My sites|on|
EOF
printf 'evil|inj|ports|dup|mysites\nevil\ninj\nports\ndup\nmysites\n../../etc\n' > "$H2/.toolbox/hotspot/allowed"
cat > "$H2/.toolbox/hotspot/sites" <<EOF
evil.com; rm -rf /
\$(touch $TMP/pwned)
\`touch $TMP/pwned2\`
good-site.invalid
2001:db8::/32 } pass all
198.51.100.0/24
EOF
HOTSPOT_GUARD_IFACE=en0 $BASH32 "$GUARD" --print-rules "$H2" > "$TMP/r4" 2> "$TMP/r4.err"
check "hostile config still parses" pf_parses "$TMP/r4"
check "hostile config: only expected shapes" rules_shaped "$TMP/r4"
check "no ';' or 'pass all' or 'evil' in rules" sh -c '! grep -v "^#" "$1" | grep -Eq ";|pass all|pass out all|evil"' _ "$TMP/r4"
check "only one '{' '}' pair per line (table, dns)" sh -c '[ "$(grep -o "}" "$1" | wc -l | tr -d " ")" -le 2 ]' _ "$TMP/r4"
check "valid entries kept (1.2.3.4, 10.0.0.0/8, 5.5.5.5)" sh -c 'l=$(grep "^table" "$1"); case "$l" in *" 1.2.3.4,"*) ;; *) exit 1;; esac; case "$l" in *10.0.0.0/8*) ;; *) exit 1;; esac; case "$l" in *5.5.5.5*) ;; *) exit 1;; esac' _ "$TMP/r4"
check "invalid IPs dropped (999.1.1.1, /33, ::1::2, 12345::1, /129)" sh -c '! grep -Eq "999\.1\.1\.1|/33|::1::2|12345::1|/129" "$1"' _ "$TMP/r4"
check "duplicate id: first wins (6.6.6.6 absent)" sh -c '! grep -q "6.6.6.6" "$1"' _ "$TMP/r4"
check "bad group ids dropped (9.9.9.9, 8.8.8.8 absent)" sh -c '! grep -Eq "9\.9\.9\.9|8\.8\.8\.8" "$1"' _ "$TMP/r4"
check "valid ports kept (22, 8000:8010, udp 53)" sh -c 'grep -q "proto tcp to any port 22$" "$1" && grep -q "proto tcp to any port 8000:8010$" "$1"' _ "$TMP/r4"
check "invalid ports dropped (0, 70000, 10-5, icmp)" sh -c '! grep -Eq "port (0|70000|10:5)$|icmp:" "$1"' _ "$TMP/r4"
check "sites: line with junk dropped whole" sh -c '! grep -q "2001:db8::/32" "$1"' _ "$TMP/r4"
check "sites: plain CIDR line kept" grep -q '198.51.100.0/24' "$TMP/r4"
check "nothing from sites was executed" sh -c '[ ! -e "$1/pwned" ] && [ ! -e "$1/pwned2" ]' _ "$TMP"
check "drops reported on stderr" grep -q 'ignored invalid' "$TMP/r4.err"

# Symlinked user files are ignored (the daemon runs as root).
H3="$TMP/home3"; mkdir -p "$H3/.toolbox/hotspot"
printf 'x|X|on|3.3.3.3\n' > "$TMP/elsewhere.conf"
ln -s "$TMP/elsewhere.conf" "$H3/.toolbox/hotspot/groups.conf"
echo x > "$H3/.toolbox/hotspot/allowed"
$BASH32 "$GUARD" --print-rules "$H3" > "$TMP/r5" 2>/dev/null
check "symlinked groups.conf ignored" sh -c '! grep -q 3.3.3.3 "$1"' _ "$TMP/r5"

check "bad usage exits non-zero" sh -c '! "$1" "$2" --print-rules 2>/dev/null' _ $BASH32 "$GUARD"
check "relative home rejected" sh -c '! "$1" "$2" --print-rules relative/home 2>/dev/null' _ $BASH32 "$GUARD"

# ---- (d) the action's dynamic menu ------------------------------------------
echo "# (d) action menu protocol"
RE_HEADER='^header=[^|]+$'
RE_SEP='^sep=$'
RE_ITEM='^item=[^|]+\|(on|off|-)\|(notify|window|admin|none)\|[^|]+$'
menu_ok() {   # every line matches the protocol
  local l n=0
  while IFS= read -r l; do
    n=$((n + 1))
    [[ $l =~ $RE_HEADER || $l =~ $RE_SEP || $l =~ $RE_ITEM ]] || { echo "     bad menu line: $l"; return 1; }
  done < "$1"
  [ $n -gt 0 ]
}

TBD="$TMP/tb"; mkdir -p "$TBD/hotspot-src" "$TBD/hotspot"
cp "$ROOT/hotspot/groups.conf" "$TBD/hotspot-src/"
export TOOLBOX_DIR="$TBD"
export TB_HOTSPOT_PLIST="$TMP/none.plist" TB_HOTSPOT_STATE="$TMP/state" TB_HOTSPOT_LOG="$TMP/log"
act() { $BASH32 "$ACTION" "$@"; }

act menu > "$TMP/m1"
check "not installed: protocol ok" menu_ok "$TMP/m1"
check "not installed: header + install item" sh -c 'grep -qx "header=Not installed" "$1" && grep -qx "item=Install guard…|-|admin|install" "$1"' _ "$TMP/m1"

touch "$TMP/fake.plist"; export TB_HOTSPOT_PLIST="$TMP/fake.plist"
mkdir -p "$TMP/libexec"; printf 'old\n' > "$TBD/hotspot-src/hotspot-guard"; printf 'older\n' > "$TMP/libexec/hotspot-guard"
TB_HOTSPOT_LIBEXEC="$TMP/libexec" act menu > "$TMP/m2u"
check "outdated root copy: update item first" sh -c 'head -1 "$1" | grep -q "^item=Update guard .*|-|admin|install$"' _ "$TMP/m2u"
cp "$TBD/hotspot-src/hotspot-guard" "$TMP/libexec/hotspot-guard"
export TB_HOTSPOT_LIBEXEC="$TMP/libexec"
act menu > "$TMP/m2"
check "current root copy: no update item" sh -c '! grep -q "Update guard" "$1"' _ "$TMP/m2"
check "standby: protocol ok" menu_ok "$TMP/m2"
check "standby: headers" sh -c 'grep -qx "header=Standby: not on hotspot" "$1" && grep -qx "header=Allowed when the hotspot connects:" "$1"' _ "$TMP/m2"
NG=$(grep -cE '^[a-z0-9-]+\|' "$ROOT/hotspot/groups.conf")
check "standby: one item per group ($NG)" sh -c '[ "$(grep -c "|notify|toggle " "$1")" -eq "$2" ]' _ "$TMP/m2" "$NG"
check "standby: section headings from ## lines" sh -c 'grep -qx "header=LLMs (AI that uses the internet)" "$1" && grep -qx "header=Apps" "$1"' _ "$TMP/m2"
check "standby: Hermes split into LLM and everything else" sh -c 'grep -q "toggle hermes-llm$" "$1" && grep -q "toggle hermes$" "$1"' _ "$TMP/m2"
check "standby: uninstall item" grep -qx 'item=Uninstall guard…|-|admin|uninstall' "$TMP/m2"
check "standby: claude off by default" grep -qx 'item=Claude|off|notify|toggle claude' "$TMP/m2"

out=$(act "toggle claude")
check "toggle (one-string arg) when standby edits defaults" sh -c 'grep -qx claude "$1/hotspot/defaults"' _ "$TBD"
check "toggle message: '$out'" sh -c 'case "$1" in "Claude: allowed when the hotspot connects") ;; *) exit 1;; esac' _ "$out"
act menu > "$TMP/m3"
check "standby: claude now ticked" grep -qx 'item=Claude|on|notify|toggle claude' "$TMP/m3"
act toggle claude >/dev/null
check "toggle again removes it" sh -c '! grep -qx claude "$1/hotspot/defaults"' _ "$TBD"
check "unknown group rejected" sh -c '! "$1" "$2" "toggle nope" >/dev/null' _ $BASH32 "$ACTION"
check "hostile id rejected" sh -c '! "$1" "$2" toggle "../x;rm" >/dev/null' _ $BASH32 "$ACTION"

printf 'active=1\nmode=auto\non_hotspot=1\nsession=1766300000\nsince=1766300000\niface=en0\ngateway=172.20.10.1\nallowed=github\nupdated=1766300020\n' > "$TMP/state"
printf 'github\n' > "$TBD/hotspot/allowed"
act menu > "$TMP/m4"
check "active: protocol ok" menu_ok "$TMP/m4"
check "active: headers" sh -c 'grep -q "^header=Blocking: on hotspot since [0-9][0-9]:[0-9][0-9]$" "$1" && grep -qx "header=Allowed right now:" "$1"' _ "$TMP/m4"
check "active: github ticked from allowed" grep -qx 'item=GitHub|on|notify|toggle github' "$TMP/m4"
now=$(date +%s)
printf '%s\n' "$((now - 7200))|OldApp|x.com" "$((now - 60))|App Store|apps.apple.com" "$((now - 30))|Hermes|github.com" "$((now - 20))|App Store|x.apple.com" "$((now - 10))|bad;name|x" > "$TMP/denied"
TB_HOTSPOT_DENIED="$TMP/denied" act menu > "$TMP/m4b"
check "active: blocked-lately line (newest first, deduped, last hour, junk dropped)" grep -qx 'header=Blocked lately: App Store, Hermes' "$TMP/m4b"
check "active: menu with denials parses" menu_ok "$TMP/m4b"
act "toggle slack" >/dev/null
check "toggle when active edits allowed" sh -c 'grep -qx slack "$1/hotspot/allowed"' _ "$TBD"

out=$(act pause); check "pause sets mode off ($out)" grep -qx off "$TBD/hotspot/mode"
act menu > "$TMP/m5"
check "paused: header + pause ticked" sh -c 'grep -qx "header=Paused: everything allowed" "$1" && grep -qx "item=Pause guard (allow everything)|on|notify|pause" "$1"' _ "$TMP/m5"
act pause >/dev/null; check "pause again: mode auto" grep -qx auto "$TBD/hotspot/mode"
act force >/dev/null; check "force sets mode force" grep -qx force "$TBD/hotspot/mode"
act menu > "$TMP/m6"
check "force: protocol ok + ticked" sh -c 'grep -qx "item=Test: force guard on|on|notify|force" "$1"' _ "$TMP/m6"
check "force: menu protocol ok" menu_ok "$TMP/m6"
act force >/dev/null; check "force again: mode auto" grep -qx auto "$TBD/hotspot/mode"
check "log without log file prints a line" sh -c '[ -n "$("$1" "$2" log)" ]' _ $BASH32 "$ACTION"

# Group titles with junk still give valid menu lines.
printf 'odd|  Spaced   title  |on|1.1.1.1\nweird id|X|on|\n' > "$TBD/hotspot/groups.conf"
rm -f "$TMP/state" "$TBD/hotspot/defaults"
act menu > "$TMP/m7"
check "custom groups.conf: protocol ok" menu_ok "$TMP/m7"
check "custom groups.conf: titles trimmed, bad id skipped" sh -c 'grep -qx "item=Spaced   title|on|notify|toggle odd" "$1" && ! grep -q weird "$1"' _ "$TMP/m7"

# ---- status rows -------------------------------------------------------------
echo "# status.d"
cp "$ROOT/hotspot/groups.conf" "$TBD/hotspot/groups.conf"
printf 'active=1\nsession=42\nallowed=claude,github\n' > "$TMP/state"
$BASH32 "$STATUS" > "$TMP/s1"
check "status active row" grep -qx 's=hotspot|info|📶 Hotspot guard on · allowing Claude, GitHub|' "$TMP/s1"
check "status badge + notify" sh -c 'grep -qx "badge=📶" "$1" && grep -q "^notify=hotspot-42|Hotspot detected: internet blocked except Claude, GitHub\." "$1"' _ "$TMP/s1"
printf 'active=1\nsession=43\nallowed=\n' > "$TMP/state"
check "status: allowing nothing" sh -c '"$1" "$2" | grep -q "allowing nothing|$"' _ $BASH32 "$STATUS"
printf 'active=0\n' > "$TMP/state"
check "status inactive: silent" sh -c '[ -z "$("$1" "$2")" ]' _ $BASH32 "$STATUS"

echo
echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
