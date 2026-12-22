#!/bin/bash
# check.sh: fast checks for everything in the repo. Run: bash tests/check.sh
# Syntax of every script, action headers, unique ids, status output format, Swift type-check,
# then the component tests (SSD sync, netgate, hotspot guard and proxy, installer), side by side.
set -u
cd "$(dirname "$0")/.."
fail=0
bad() { echo "FAIL $*"; fail=1; }

echo "== bash -n"
while IFS= read -r -d '' f; do
  if head -1 "$f" | grep -q python; then
    /usr/bin/python3 -I -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "$f" || bad "syntax: $f"
  else
    bash -n "$f" || bad "syntax: $f"
  fi
done < <(find bin actions status.d ssd-sync hotspot netgate tests scripts install.sh uninstall.sh get.sh -type f \( -name '*.sh' -o -perm -u+x \) ! -name '*.plist' ! -name '*.conf' ! -name '*.md' -print0)

echo "== action headers"
ids=$(mktemp)
for f in actions/*/*.sh; do
  head -30 "$f" | grep -q '^# title: ' || bad "no title: $f"
  out=$(head -30 "$f" | sed -n 's/^# output: //p')
  case "${out:-notify}" in notify|window|none|menu) ;; *) bad "bad output '$out': $f" ;; esac
  basename "$f" .sh | sed -E 's/^[0-9]+[ _-]+//' >> "$ids"
done
dup=$(sort "$ids" | uniq -d); [ -z "$dup" ] || bad "duplicate ids: $dup"

echo "== status output"
T=$(mktemp -d); cp bin/lib.sh "$T/"; mkdir -p "$T/status.d"; cp status.d/*.sh "$T/status.d/" 2>/dev/null
TOOLBOX_DIR="$T" bash bin/status.sh > "$T/out" 2>"$T/err"
[ -s "$T/err" ] && { bad "status.sh wrote to stderr:"; cat "$T/err"; }
grep -vE '^(s=[a-z0-9-]+\|(ok|warn|crit|info)\|[^|]+\|[a-z0-9-]*|badge=.+|notify=[^|]+\|.+)$' "$T/out" && bad "malformed status lines above"
# every click target must be a real action id
for c in $(sed -n 's/^s=[^|]*|[^|]*|[^|]*|//p' "$T/out" | grep .); do grep -qx "$c" "$ids" || bad "status click '$c' is not an action id"; done
cat "$T/out" | sed 's/^/   /'
rm -rf "$T" "$ids"

echo "== swift + component tests (in parallel)"
L=$(mktemp -d)
swiftc -swift-version 5 -typecheck app/Toolbox.swift > "$L/swift" 2>&1 & pids="$!:swift"
for t in ssd_sync netgate hotspot hotspot_proxy install; do
  bash "tests/test_$t.sh" > "$L/$t" 2>&1 & pids="$pids $!:$t"
done
for p in $pids; do
  if wait "${p%%:*}"; then r=$(tail -1 "$L/${p#*:}"); echo "   ${p#*:}: ${r:-ok}"
  else cat "$L/${p#*:}"; bad "${p#*:}"; fi
done
rm -rf "$L"

echo; [ $fail -eq 0 ] && echo "ALL CHECKS PASSED" || echo "SOME CHECKS FAILED"; exit $fail
