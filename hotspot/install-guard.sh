#!/bin/bash
# install-guard.sh: install the hotspot guard LaunchDaemon. Run AS ROOT by the Toolbox app
# (📶 Hotspot Guard > Install guard…), which sets TOOLBOX_HOME, TOOLBOX_UID and TOOLBOX_DIR.
# Does not rely on $HOME (that is root's home in an admin run).
set -u
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 022

LABEL=com.alessio.toolbox.hotspot
PLABEL=com.alessio.toolbox.hotspot-proxy
LIBEXEC=/usr/local/libexec/toolbox
PLIST=/Library/LaunchDaemons/$LABEL.plist
PPLIST=/Library/LaunchDaemons/$PLABEL.plist

fail() { echo "Hotspot guard install failed: $*"; exit 1; }

[ "$(id -u)" = 0 ] || fail "needs root (use Install guard… in the menu)"
U_HOME=${TOOLBOX_HOME:-}
U_ID=${TOOLBOX_UID:-}
[[ $U_ID =~ ^[0-9]+$ ]] || fail "TOOLBOX_UID not set"
[ "$U_ID" != 0 ] || fail "TOOLBOX_UID is root; run it from your own account"
# The home goes into an XML plist and a sed replacement: allow plain path characters only.
RE_HOME='^/[A-Za-z0-9._/ -]+$'
[[ $U_HOME =~ $RE_HOME ]] || fail "TOOLBOX_HOME missing or unusual: '$U_HOME'"
[ -d "$U_HOME" ] || fail "no such folder: $U_HOME"
U_DIR=${TOOLBOX_DIR:-$U_HOME/.toolbox}
SRC="$(cd "$(dirname "$0")" && pwd)"
[ -f "$SRC/hotspot-guard" ] || SRC="$U_DIR/hotspot-src"
for f in hotspot-guard hotspot-proxy groups.conf $LABEL.plist $PLABEL.plist; do
  [ -f "$SRC/$f" ] || fail "missing $SRC/$f (run the Toolbox installer again)"
done

# Python for the per-app proxy, checked before anything is installed. /usr/bin/python3 is a shim that
# opens an install dialog when there are no developer tools, so ask xcode-select first.
PY=/Library/Developer/CommandLineTools/usr/bin/python3
if [ ! -x "$PY" ]; then
  xcode-select -p >/dev/null 2>&1 || fail "it needs python3 from Apple's Command Line Tools. In Terminal, run: xcode-select --install"
  PY=/usr/bin/python3
fi
"$PY" -I -c 'import ctypes, socket' 2>/dev/null || fail "python3 does not work. In Terminal, run: xcode-select --install"

# 1. Daemon (root-owned so the user cannot change what runs as root).
mkdir -p "$LIBEXEC" && chown root:wheel "$LIBEXEC" && chmod 0755 "$LIBEXEC" || fail "cannot create $LIBEXEC"
install -o root -g wheel -m 0755 "$SRC/hotspot-guard" "$LIBEXEC/hotspot-guard" || fail "cannot copy hotspot-guard"
install -o root -g wheel -m 0644 "$SRC/groups.conf" "$LIBEXEC/groups.conf" || fail "cannot copy groups.conf"
install -o root -g wheel -m 0755 "$SRC/hotspot-proxy" "$LIBEXEC/hotspot-proxy" || fail "cannot copy hotspot-proxy"

# 2. The user's files (theirs to edit; the daemon only reads them, sanitised).
HS="$U_DIR/hotspot"
[ -L "$HS" ] && fail "$HS is a symlink"
mkdir -p "$HS" || fail "cannot create $HS"
[ -f "$HS/mode" ] || echo auto > "$HS/mode"
[ -f "$HS/allowed" ] || : > "$HS/allowed"
[ -f "$HS/groups.conf" ] || cp "$SRC/groups.conf" "$HS/groups.conf"
if [ ! -f "$HS/sites" ]; then
  cat > "$HS/sites" <<'SITES'
# My sites: one domain per line, allowed when "My sites (edit list)" is ticked in the 📶 menu.
# A site usually needs its www. name too, and sometimes its CDN names.
# example.com
# www.example.com
SITES
fi
chown "$U_ID" "$U_DIR" "$HS" "$HS/mode" "$HS/allowed" "$HS/groups.conf" "$HS/sites" 2>/dev/null
chmod 0755 "$HS"

# 3. LaunchDaemon.
tmp=$(mktemp /tmp/toolbox-hotspot-plist.XXXXXX) || fail "mktemp"
sed -e "s|__HOME__|$U_HOME|g" -e "s|__UID__|$U_ID|g" "$SRC/$LABEL.plist" > "$tmp"
plutil -lint "$tmp" >/dev/null || { rm -f "$tmp"; fail "generated plist is invalid"; }
install -o root -g wheel -m 0644 "$tmp" "$PLIST" || { rm -f "$tmp"; fail "cannot write $PLIST"; }
rm -f "$tmp"
touch /var/log/toolbox-hotspot.log && chmod 0644 /var/log/toolbox-hotspot.log

# 4. The per-app proxy.
tmp=$(mktemp /tmp/toolbox-hotspot-plist.XXXXXX) || fail "mktemp"
sed -e "s|__PYTHON__|$PY|g" "$SRC/$PLABEL.plist" > "$tmp"
plutil -lint "$tmp" >/dev/null || { rm -f "$tmp"; fail "generated proxy plist is invalid"; }
install -o root -g wheel -m 0644 "$tmp" "$PPLIST" || { rm -f "$tmp"; fail "cannot write $PPLIST"; }
rm -f "$tmp"

launchctl bootout system/$PLABEL >/dev/null 2>&1
launchctl bootstrap system "$PPLIST" || fail "launchctl bootstrap failed (proxy)"
launchctl bootout system/$LABEL >/dev/null 2>&1
launchctl bootstrap system "$PLIST" || fail "launchctl bootstrap failed"

echo "Hotspot guard installed: it blocks the internet whenever the iPhone hotspot connects."
