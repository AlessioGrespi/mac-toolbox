#!/bin/bash
# title: Hotspot guard
# output: menu
#
# While the Mac is on the iPhone personal hotspot, a root daemon (hotspot/hotspot-guard) blocks
# outbound internet except for the groups ticked here. This script draws the menu and edits the
# user's files in ~/.toolbox/hotspot/; the daemon picks changes up within seconds.
#   allowed   groups allowed in the current hotspot session
#   defaults  groups allowed when a new session starts (seeded from groups.conf on first edit)
#   mode      auto | force (test) | off (paused)
# Subcommands: menu, toggle <id>, pause, force, edit-groups, edit-sites, log, install, uninstall.

export PATH="/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"
TB="${TOOLBOX_DIR:-$HOME/.toolbox}"
HS="$TB/hotspot"
SRC="$TB/hotspot-src"
# The overrides are for tests only.
PLIST="${TB_HOTSPOT_PLIST:-/Library/LaunchDaemons/com.alessio.toolbox.hotspot.plist}"
STATE="${TB_HOTSPOT_STATE:-/var/run/toolbox-hotspot.state}"
LOGF="${TB_HOTSPOT_LOG:-/var/log/toolbox-hotspot.log}"
DENIED="${TB_HOTSPOT_DENIED:-/var/run/toolbox-hotspot.denied}"
LIBEXEC="${TB_HOTSPOT_LIBEXEC:-/usr/local/libexec/toolbox}"
RE_ID='^[a-z0-9-]+$'

installed() { [ -f "$PLIST" ]; }
# The root copies differ from the ones ./install.sh put in hotspot-src (or the proxy is missing).
outdated() {
  local f
  for f in hotspot-guard hotspot-proxy; do
    [ -f "$SRC/$f" ] || continue
    cmp -s "$SRC/$f" "$LIBEXEC/$f" || return 0
  done
  return 1
}
groups_file() { if [ -f "$HS/groups.conf" ]; then echo "$HS/groups.conf"; else echo "$SRC/groups.conf"; fi; }

# One "id|Title|on/off" line per valid group, groups.conf order, first definition wins.
# "## Heading" lines come out as "#h|Heading|" (with headings=1 only).
list_groups() {
  local f id title def rest
  f=$(groups_file); [ -f "$f" ] || return 0
  tr -d '\r' < "$f" | sed -e 's/^##[[:space:]]*\(.*\)$/#h|\1/' -e '/^#h|/!s/#.*//' | while IFS='|' read -r id title def rest; do
    if [ "$id" = "#h" ]; then
      [ "${headings:-0}" = 1 ] || continue
      title=$(printf '%s' "$title" | tr -d '\000-\037' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
      [ -n "$title" ] && echo "#h|$title|"
      continue
    fi
    id=$(printf '%s' "$id" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
    def=$(printf '%s' "$def" | tr -d '[:space:]')
    [[ $id =~ $RE_ID ]] || continue
    title=$(printf '%s' "$title" | tr -d '\000-\037' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
    [ -n "$title" ] || title=$id
    case $def in on|off) ;; *) def=off ;; esac
    echo "$id|$title|$def"
  done | awk -F'|' '$1 == "#h" || !seen[$1]++'
}

# Apps the proxy refused in the last hour, newest first: "Name, Name, Name".
recent_denials() {
  [ -r "$DENIED" ] || return 0
  local cut; cut=$(( $(date +%s) - 3600 ))
  awk -F'|' -v c="$cut" '$1 >= c && $2 ~ /^[A-Za-z0-9 ._()+-]+$/ { print $2 }' "$DENIED" | tail -r | awk '!s[$0]++' | head -6 | paste -sd, - | sed 's/,/, /g'
}

group_title() { list_groups | awk -F'|' -v id="$1" '$1 == id { print $2; exit }'; }

# Valid ids listed in a file (comments and junk ignored).
ids_in() { [ -f "$1" ] && tr -d '\r' < "$1" | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep -E "$RE_ID"; }

S_ACTIVE=0; S_SINCE=""; S_ALLOWED=""
read_state() {
  local k v
  [ -r "$STATE" ] || return 0
  while IFS='=' read -r k v; do
    case $k in
      active) [ "$v" = 1 ] && S_ACTIVE=1 ;;
      since) case $v in ''|*[!0-9]*) ;; *) S_SINCE=$v ;; esac ;;
      allowed) S_ALLOWED=$v ;;
    esac
  done < "$STATE"
}
active() { installed && [ "$S_ACTIVE" = 1 ]; }

cur_mode() {
  local m; m=$(tr -d '\r' 2>/dev/null < "$HS/mode" | sed 's/#.*//' | tr -d '[:space:]')
  case $m in auto|force|off) echo "$m" ;; *) echo auto ;; esac
}
set_mode() { mkdir -p "$HS" && printf '%s\n' "$1" > "$HS/mode"; }

# File the toggles edit: this session's list while blocking, otherwise the defaults for next time.
target_file() { if active; then echo "$HS/allowed"; else echo "$HS/defaults"; fi; }

seed_defaults() {
  [ -f "$HS/defaults" ] && return 0
  mkdir -p "$HS"
  { echo "# Groups allowed when a hotspot session starts (edited from the 📶 menu)."
    list_groups | awk -F'|' '$3 == "on" { print $1 }'; } > "$HS/defaults"
}

# Is group $1 ticked right now?
is_on() {
  local f; f=$(target_file)
  if [ -f "$f" ]; then ids_in "$f" | grep -Fxq "$1"; return; fi
  [ "$f" = "$HS/defaults" ] && list_groups | grep -q "^$1|.*|on\$"
}

menu() {
  if ! installed; then
    echo "header=Not installed"
    # The per-app proxy is Python. Ask xcode-select: running the python3 shim would open a dialog.
    if ! xcode-select -p >/dev/null 2>&1; then
      echo "header=Needs Apple's Command Line Tools. In Terminal, run:"
      echo "header=xcode-select --install"
      return
    fi
    echo "sep="
    echo "item=Install guard…|-|admin|install"
    return
  fi
  if outdated; then echo "item=Update guard (new version, asks for password)…|-|admin|install"; echo "sep="; fi
  read_state
  local mode; mode=$(cur_mode)
  if [ "$mode" = off ]; then
    echo "header=Paused: everything allowed"
  elif active; then
    local t="--:--"; [ -n "$S_SINCE" ] && t=$(date -r "$S_SINCE" +%H:%M)
    if [ "$mode" = force ]; then echo "header=Blocking: test mode since $t"; else echo "header=Blocking: on hotspot since $t"; fi
  else
    echo "header=Standby: not on hotspot"
  fi
  if active; then echo "header=Allowed right now:"; else echo "header=Allowed when the hotspot connects:"; fi
  local id title def st blocked
  if active; then
    blocked=$(recent_denials)
    [ -n "$blocked" ] && echo "header=Blocked lately: $blocked"
  fi
  while IFS='|' read -r id title def; do
    [ -n "$id" ] || continue
    if [ "$id" = "#h" ]; then echo "sep="; echo "header=$title"; continue; fi
    if is_on "$id"; then st=on; else st=off; fi
    echo "item=$title|$st|notify|toggle $id"
  done <<EOF
$(headings=1 list_groups)
EOF
  echo "sep="
  if [ "$mode" = off ]; then st=on; else st=off; fi
  echo "item=Pause guard (allow everything)|$st|notify|pause"
  if [ "$mode" = force ]; then st=on; else st=off; fi
  echo "item=Test: force guard on|$st|notify|force"
  echo "item=Edit groups…|-|none|edit-groups"
  echo "item=Edit my sites…|-|none|edit-sites"
  echo "item=Show log|-|window|log"
  echo "sep="
  echo "item=Uninstall guard…|-|admin|uninstall"
}

toggle() {
  local id=$1 title f tmp
  [[ $id =~ $RE_ID ]] || { echo "Unknown group"; return 1; }
  title=$(group_title "$id")
  [ -n "$title" ] || { echo "Unknown group: $id"; return 1; }
  read_state
  f=$(target_file)
  [ "$f" = "$HS/defaults" ] && seed_defaults
  mkdir -p "$HS"; [ -f "$f" ] || : > "$f"
  tmp=$(mktemp "$HS/.toggle.XXXXXX") || { echo "Could not edit $f"; return 1; }
  if ids_in "$f" | grep -Fxq "$id"; then
    awk -v id="$id" '{ l = $0; sub(/#.*/, "", l); gsub(/^[[:space:]]+|[[:space:]]+$/, "", l); if (l != id) print }' "$f" > "$tmp"
    # Write in place (not mv) so launchd's WatchPaths sees the change.
    cat "$tmp" > "$f"; rm -f "$tmp"
    if active; then echo "$title: blocked"; else echo "$title: blocked when the hotspot connects"; fi
  else
    cat "$f" > "$tmp"; echo "$id" >> "$tmp"
    cat "$tmp" > "$f"; rm -f "$tmp"
    if active; then echo "$title: allowed"; else echo "$title: allowed when the hotspot connects"; fi
  fi
}

ensure_user_files() {
  mkdir -p "$HS"
  [ -f "$HS/groups.conf" ] || { [ -f "$SRC/groups.conf" ] && cp "$SRC/groups.conf" "$HS/groups.conf"; }
  [ -f "$HS/sites" ] || printf '%s\n' \
    '# My sites: one domain per line, allowed when "My sites (edit list)" is ticked in the 📶 menu.' \
    '# A site usually needs its www. name too, and sometimes its CDN names.' \
    '# example.com' '# www.example.com' > "$HS/sites"
}

# The app passes the item's argument as one string ("toggle claude"): split it.
if [ $# -eq 1 ]; then set -f; set -- $1; set +f; fi

case "${1:-menu}" in
  menu) menu ;;
  toggle) toggle "${2:-}" ;;
  pause)
    if [ "$(cur_mode)" = off ]; then set_mode auto; echo "Hotspot guard back on"
    else set_mode off; echo "Hotspot guard paused: everything allowed"; fi ;;
  force)
    if [ "$(cur_mode)" = force ]; then set_mode auto; echo "Test mode off: guard only blocks on the hotspot"
    else set_mode force; echo "Test mode on: blocking now as if on the hotspot"; fi ;;
  edit-groups)
    ensure_user_files
    [ -f "$HS/groups.conf" ] || { echo "No groups.conf found (run the Toolbox installer again)"; exit 1; }
    open -e "$HS/groups.conf"; echo "Editing groups: changes apply within 20 s" ;;
  edit-sites)
    ensure_user_files
    open -e "$HS/sites"; echo "Editing my sites: tick \"My sites\" to allow them" ;;
  log)
    if [ -r "$LOGF" ]; then tail -50 "$LOGF"; else echo "No log yet ($LOGF)"; fi ;;
  install)
    [ -f "$SRC/install-guard.sh" ] || { echo "Missing $SRC/install-guard.sh (run the Toolbox installer again)"; exit 1; }
    exec /bin/bash "$SRC/install-guard.sh" ;;
  uninstall)
    [ -f "$SRC/uninstall-guard.sh" ] || { echo "Missing $SRC/uninstall-guard.sh (run the Toolbox installer again)"; exit 1; }
    exec /bin/bash "$SRC/uninstall-guard.sh" ;;
  *) echo "Unknown command: $1"; exit 1 ;;
esac
