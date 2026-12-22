#!/bin/bash
# Tests for hotspot/hotspot-proxy, run unprivileged against a local web server (no root, no pf,
# no system proxy change). Loopback auto-allow is switched off so the rules decide.
#   bash tests/test_hotspot_proxy.sh
set -u
cd "$(dirname "$0")/.."
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "ok   $*"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $*"; }

T=$(mktemp -d "${TMPDIR:-/tmp}/tbproxy.XXXXXX")
free_port() { /usr/bin/python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'; }
WEB=$(free_port); PROXY=$(free_port)
mkdir -p "$T/www" && echo hello > "$T/www/index.html"
(cd "$T/www" && exec /usr/bin/python3 -I -m http.server "$WEB" --bind 127.0.0.1 >/dev/null 2>&1) & WEB_PID=$!
TB_PROXY_PORT=$PROXY TB_PROXY_POLICY="$T/policy" TB_PROXY_DENIED="$T/denied" TB_PROXY_LOG="$T/log" \
  TB_PROXY_LOCAL_OK=0 /usr/bin/python3 -I hotspot/hotspot-proxy & PROXY_PID=$!
cleanup() { kill "$PROXY_PID" "$WEB_PID" 2>/dev/null; wait 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
for _ in $(seq 50); do nc -z 127.0.0.1 "$PROXY" 2>/dev/null && nc -z 127.0.0.1 "$WEB" 2>/dev/null && break; sleep 0.1; done

# code <url> [curl args]: HTTP status through the proxy.
# A refused CONNECT shows as http_code 000 with the proxy's answer in http_connect.
code() { local u=$1 c; shift; c=$(curl -s -o /dev/null -w '%{http_code} %{http_connect}' --max-time 10 -x "http://127.0.0.1:$PROXY" "$@" "$u"); case $c in "000 "*) echo "${c#000 }" ;; *) echo "${c%% *}" ;; esac; }
expect() { local d=$1 want=$2; shift 2; local got; got=$(code "$@"); [ "$got" = "$want" ] && ok "$d ($got)" || bad "$d: want $want, got $got"; }
policy() { printf '%s\n' "$@" > "$T/policy"; sleep 1.1; }   # mtime has 1 s resolution on some fs

URL="http://127.0.0.1:$WEB/"
rm -f "$T/policy"
expect "no policy file: everything allowed (plain http)" 200 "$URL"
expect "no policy file: everything allowed (CONNECT tunnel)" 200 "$URL" --proxytunnel

policy "# nothing allowed"
expect "empty policy: blocked" 403 "$URL"
expect "empty policy: CONNECT blocked" 403 "$URL" --proxytunnel
sleep 0.5
# The name is curl's *responsible* app (the terminal app it was started from), as for Safari's
# WebKit networking process.
grep -Eq '^[0-9]+\|[A-Za-z][^|]*\|127\.0\.0\.1$' "$T/denied" 2>/dev/null && ! grep -q 'unknown app' "$T/denied" \
  && ok "denial recorded with app name ($(cut -d'|' -f2 "$T/denied" | head -1))" || bad "denied file: $(cat "$T/denied" 2>/dev/null)"
grep -q 'blocked .* -> 127.0.0.1' "$T/log" && ok "denial logged" || bad "log: $(cat "$T/log")"

policy "app /usr/bin/curl"
expect "app rule matches curl" 200 "$URL"
expect "app rule matches curl (CONNECT)" 200 "$URL" --proxytunnel
policy "app /Safari.app/"
expect "other app's rule does not match curl" 403 "$URL"

policy "domain localhost"
expect "domain rule" 200 "http://localhost:$WEB/"
expect "domain rule does not cover other hosts" 403 "$URL"
policy "domain host"
expect "domain rule is a suffix match on labels, not text (localhost != host)" 403 "http://localhost:$WEB/"

policy "cidr 127.0.0.0/8"
expect "cidr rule" 200 "$URL"
policy "port $WEB"
expect "port rule" 200 "$URL"
policy "port 1-$((WEB - 1))"
expect "port range excludes" 403 "$URL"

policy "app /usr/bin/curl" "junk line here" "app \$(reboot)" "cidr notanet" "port x"
expect "junk policy lines ignored, valid ones kept" 200 "$URL"

body=$(curl -s --max-time 10 -x "http://127.0.0.1:$PROXY" "$URL")
[ "$body" = hello ] && ok "content relayed" || bad "body: $body"

r=$(printf 'NONSENSE\r\n\r\n' | nc -w 3 127.0.0.1 "$PROXY" | head -1 | tr -d '\r')
[ "$r" = "HTTP/1.1 400 Bad Request" ] && ok "malformed request: 400" || bad "malformed: $r"
r=$(printf 'GET ftp://x/ HTTP/1.1\r\n\r\n' | nc -w 3 127.0.0.1 "$PROXY" | head -1 | tr -d '\r')
[ "$r" = "HTTP/1.1 400 Bad Request" ] && ok "non-http scheme: 400" || bad "scheme: $r"
kill -0 "$PROXY_PID" 2>/dev/null && ok "proxy still running after bad input" || bad "proxy died"

echo; echo "passed $PASS, failed $FAIL"
[ "$FAIL" = 0 ]
