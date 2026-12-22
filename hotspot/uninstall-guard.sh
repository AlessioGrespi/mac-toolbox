#!/bin/bash
# uninstall-guard.sh: remove the hotspot guard LaunchDaemon. Run AS ROOT by the Toolbox app.
# Keeps the user's files in ~/.toolbox/hotspot/ and the log.
set -u
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

LABEL=com.alessio.toolbox.hotspot
ANCHOR=com.apple/toolbox-hotspot
TOKEN_FILE=/var/run/toolbox-hotspot.token

[ "$(id -u)" = 0 ] || { echo "Hotspot guard uninstall needs root"; exit 1; }

launchctl bootout system/$LABEL >/dev/null 2>&1
# Switch the system web proxy back off (only if the guard turned it on), then stop the proxy.
MARK=/var/run/toolbox-hotspot.sysproxy
svc=$(head -1 "$MARK" 2>/dev/null)
if [[ $svc =~ ^[A-Za-z0-9\ ._()-]{1,64}$ ]]; then
  networksetup -setwebproxystate "$svc" off >/dev/null 2>&1
  networksetup -setsecurewebproxystate "$svc" off >/dev/null 2>&1
fi
launchctl bootout system/com.alessio.toolbox.hotspot-proxy >/dev/null 2>&1
pfctl -a "$ANCHOR" -F all >/dev/null 2>&1
tok=$(cat "$TOKEN_FILE" 2>/dev/null)
[[ $tok =~ ^[0-9]+$ ]] && pfctl -X "$tok" >/dev/null 2>&1
rm -f /Library/LaunchDaemons/$LABEL.plist /Library/LaunchDaemons/com.alessio.toolbox.hotspot-proxy.plist \
      /usr/local/libexec/toolbox/hotspot-guard /usr/local/libexec/toolbox/groups.conf \
      /usr/local/libexec/toolbox/hotspot-proxy "$MARK" /var/run/toolbox-hotspot.proxy \
      /var/run/toolbox-hotspot.proxy.tmp /var/run/toolbox-hotspot.denied /var/run/toolbox-hotspot.denied.tmp \
      /var/run/toolbox-hotspot.state /var/run/toolbox-hotspot.token /var/run/toolbox-hotspot.hash \
      /var/run/toolbox-hotspot.dropped /var/run/toolbox-hotspot.rules /var/run/toolbox-hotspot.addrs \
      /var/run/toolbox-hotspot.allowed.tmp /var/run/toolbox-hotspot.state.tmp
rmdir /usr/local/libexec/toolbox 2>/dev/null
echo "$(date '+%Y-%m-%d %H:%M:%S') guard uninstalled" >> /var/log/toolbox-hotspot.log

echo "Hotspot guard uninstalled: nothing is blocked. Your groups and sites are kept."
