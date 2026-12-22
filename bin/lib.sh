# lib.sh: shared settings and helpers for Toolbox scripts. Source it with:
#   . "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"
# Override any setting below in ~/.toolbox/config (plain shell, sourced near the end).

export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$HOME/.local/bin:$HOME/.lmstudio/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
TOOLBOX_DIR="${TOOLBOX_DIR:-$HOME/.toolbox}"
STATE="$TOOLBOX_DIR/state"
mkdir -p "$STATE" 2>/dev/null

# Home NAS (SMB share). Empty = no NAS: its menu items and status rows are hidden.
NAS_URL=""                              # e.g. smb://nas.local/Share
NAS_MOUNT=""                            # e.g. /Volumes/Share

# Networks, recognised by their default gateway.
HOME_GATEWAYS=""                        # home router, e.g. 192.168.1.1
HOTSPOT_GATEWAYS="172.20.10.1"          # iPhone personal hotspot (Wi-Fi or USB)

NETLOG_DIR="$HOME/Scripts/netlog"
GITHUB_DIR="$HOME/Documents/GitHub"

LR_DIR="$HOME/Pictures/Lightroom"
LR_CATALOG="$LR_DIR/Lightroom Catalog.lrcat"
LR_BACKUP_DIR=""                        # empty = "Lightroom Catalogue Backups" on the NAS (set below)
LR_BACKUP_WARN_DAYS=14

# SSD -> NAS sync (set up from the menu: SSD Sync > Set up)
SSD_SYNC_CONF="$TOOLBOX_DIR/ssd-sync.conf"

# ---- helpers ---------------------------------------------------------------

now() { date +%s; }

# Run a command, kill it after N seconds (macOS has no `timeout`).
with_timeout() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }

default_gateway() { route -n get default 2>/dev/null | awk '/gateway:/{print $2; exit}'; }
default_iface()   { route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}'; }

on_gateway_list() { local gw g; gw=$(default_gateway); [ -n "$gw" ] || return 1
  for g in $1; do [ "$gw" = "$g" ] && return 0; done; return 1; }
on_home_wifi() { on_gateway_list "$HOME_GATEWAYS"; }
on_hotspot()   { on_gateway_list "$HOTSPOT_GATEWAYS"; }

nas_configured() { [ -n "$NAS_URL" ] && [ -n "$NAS_MOUNT" ]; }
nas_mounted() { [ -n "$NAS_MOUNT" ] && mount | grep -qF " on $NAS_MOUNT (smbfs"; }

# Mount the NAS (Keychain has the login). Returns 0 once mounted.
mount_nas() {
  nas_mounted && return 0
  nas_configured || return 1
  osascript -e "mount volume \"$NAS_URL\"" >/dev/null 2>&1
  local i=0; while [ $i -lt 20 ]; do nas_mounted && return 0; sleep 0.5; i=$((i+1)); done
  return 1
}

# Optional tools. Without the Command Line Tools, /usr/bin/git, python3, xcrun and swiftc are
# shims that open an install dialog when run: check these first, never run the shim to find out.
have_devtools() { xcode-select -p >/dev/null 2>&1; }
have_git() { case "$(command -v git)" in "") return 1 ;; /usr/bin/git) have_devtools ;; esac; }
have_brew() { command -v brew >/dev/null; }
brew_opt() { [ -d "/opt/homebrew/opt/$1" ] || [ -d "/usr/local/opt/$1" ]; }   # Apple silicon | Intel
have_docker() { [ -d /Applications/Docker.app ]; }
have_lmstudio() { [ -x "$HOME/.lmstudio/bin/lms" ]; }

lr_running() { pgrep -f "Adobe Lightroom Classic.app/Contents/MacOS" >/dev/null; }

# Human sizes from kilobytes (hk) or bytes (hb).
hk() { awk -v k="$1" 'BEGIN{ b=k*1024; if (b>=1e12) printf "%.1f TB", b/1e12; else if (b>=1e9) printf "%.1f GB", b/1e9; else if (b>=1e6) printf "%.0f MB", b/1e6; else printf "%.0f KB", k }'; }
hb() { awk -v b="$1" 'BEGIN{ if (b>=1e12) printf "%.1f TB", b/1e12; else if (b>=1e9) printf "%.1f GB", b/1e9; else if (b>=1e6) printf "%.0f MB", b/1e6; else printf "%.0f KB", b/1e3 }'; }
size_k() { du -sk "$1" 2>/dev/null | awk '{s+=$1} END{print s+0}'; }

ago() { local s=$1
  if [ "$s" -lt 90 ]; then echo "${s}s"; elif [ "$s" -lt 5400 ]; then echo "$((s/60))m"
  elif [ "$s" -lt 172800 ]; then echo "$((s/3600))h"; else echo "$((s/86400))d"; fi; }

# macOS notification (argv, so quotes in the text are safe).
notify() {
  osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' -e 'end run' "$1" "$2" >/dev/null 2>&1 || true
}

# Local overrides (settings or functions), read after everything above.
[ -f "$TOOLBOX_DIR/config" ] && . "$TOOLBOX_DIR/config"

# Values derived from the config. A mount point must be a folder below /, otherwise it counts as
# not set, so "$NAS_MOUNT/..." can never point at the system disk's root.
while [ "${NAS_MOUNT%/}" != "$NAS_MOUNT" ]; do NAS_MOUNT=${NAS_MOUNT%/}; done
case "$NAS_MOUNT" in /*) ;; *) NAS_MOUNT="" ;; esac
[ -n "$LR_BACKUP_DIR" ] || LR_BACKUP_DIR="${NAS_MOUNT:+$NAS_MOUNT/Lightroom Catalogue Backups}"
