#!/bin/bash
# title: Network info
# output: window
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
iface=$(default_iface); gw=$(default_gateway)
if [ -z "$iface" ]; then echo "Offline: no default route."; exit 0; fi
where="unknown network"; on_home_wifi && where="home Wi-Fi"; on_hotspot && where="iPhone hotspot"
echo "Network:    $where"
echo "Interface:  $iface  ($(networksetup -listallhardwareports | awk -v i="$iface" '/Hardware Port/{p=$0; sub(/Hardware Port: /,"",p)} $2==i{print p}'))"
echo "Local IP:   $(ipconfig getifaddr "$iface" 2>/dev/null)"
echo "Gateway:    $gw"
echo "DNS:        $(scutil --dns | awk '/nameserver\[/{print $3}' | awk '!s[$0]++' | head -4 | tr '\n' ' ')"
echo "Public IP:  $(curl -s -m 5 https://api.ipify.org || echo '?')"
echo
echo "Ping 1.1.1.1:"; ping -c 3 -q 1.1.1.1 2>&1 | tail -2
if nas_configured; then
  host=${NAS_URL#*://}; host=${host%%/*}; host=${host##*@}; host=${host%%:*}
  echo; echo "NAS ($host):"; ping -c 1 -t 2 "$host" >/dev/null 2>&1 && echo "  reachable" || echo "  not reachable"
fi
