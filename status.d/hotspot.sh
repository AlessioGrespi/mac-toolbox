#!/bin/bash
# Status rows for the hotspot guard (see hotspot/hotspot-guard). Fast: reads the daemon's state
# file and the default route only; no DNS.
TB="${TOOLBOX_DIR:-$HOME/.toolbox}"
HS="$TB/hotspot"
PLIST="${TB_HOTSPOT_PLIST:-/Library/LaunchDaemons/com.alessio.toolbox.hotspot.plist}"
STATE="${TB_HOTSPOT_STATE:-/var/run/toolbox-hotspot.state}"
RE_ID='^[a-z0-9-]+$'

group_titles() {   # $1 = comma-separated ids -> "Title, Title"
  local f="$HS/groups.conf"; [ -f "$f" ] || f="$TB/hotspot-src/groups.conf"
  printf '%s\n' "$1" | tr ',' '\n' | grep -E "$RE_ID" | while read -r id; do
    t=$(tr -d '\r' < "$f" 2>/dev/null | sed 's/#.*//' | awk -F'|' -v id="$id" '{ g = $1; gsub(/^[[:space:]]+|[[:space:]]+$/, "", g) } g == id { print $2; exit }' \
        | tr -d '\000-\037|' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
    echo "${t:-$id}"
  done | awk 'NR > 1 { printf ", " } { printf "%s", $0 }'
}

if [ -f "$PLIST" ]; then
  active=0; session=""; allowed=""
  if [ -r "$STATE" ]; then
    while IFS='=' read -r k v; do
      case $k in
        active) [ "$v" = 1 ] && active=1 ;;
        session) case $v in ''|*[!0-9]*) ;; *) session=$v ;; esac ;;
        allowed) allowed=$v ;;
      esac
    done < "$STATE"
  fi
  if [ "$active" = 1 ]; then
    list=$(group_titles "$allowed"); [ -n "$list" ] || list="nothing"
    echo "s=hotspot|info|📶 Hotspot guard on · allowing $list|"
    echo "badge=📶"
    echo "notify=hotspot-${session:-0}|Hotspot detected: internet blocked except $list. Toggle groups under 📶 Hotspot Guard."
  fi
  exit 0
fi

# Not installed: mention it when on the hotspot.
gateways="${HOTSPOT_GATEWAYS:-172.20.10.1}"
[ -f "$HS/gateways" ] && gateways="$gateways $(sed 's/#.*//' "$HS/gateways" | tr -cd '0-9A-Fa-f.:\n ' | tr '\n' ' ')"
gw=$(/sbin/route -n get default 2>/dev/null | awk '/gateway:/{print $2; exit}')
[ -n "$gw" ] || exit 0
for g in $gateways; do
  if [ "$gw" = "$g" ]; then echo "s=hotspot|info|On hotspot · guard not installed (📶 menu)|"; break; fi
done
exit 0
