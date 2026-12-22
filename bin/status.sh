#!/bin/bash
# status.sh: the status rows at the top of the Toolbox menu. Format (see README):
#   s=<id>|<ok|warn|crit|info>|<text>|<action id to run on click>
#   badge=<text>   notify=<id>|<text>
# Must stay fast (< 2 s). Slow checks refresh in the background into $STATE.
. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"

row() { printf 's=%s|%s|%s|%s\n' "$1" "$2" "$3" "${4:-}"; }
NOW=$(now)

# Refresh a cached command's output in the background when older than N seconds.
bg_cache() { # name max_age cmd...
  local f="$STATE/$1" max=$2; shift 2
  if [ -f "$f" ] && [ $((NOW - $(stat -f %m "$f"))) -lt "$max" ]; then return; fi
  if [ -f "$f.lock" ] && [ $((NOW - $(stat -f %m "$f.lock"))) -lt 900 ]; then return; fi
  touch "$f.lock"
  ( "$@" > "$f.tmp" 2>/dev/null; mv "$f.tmp" "$f"; rm -f "$f.lock" ) </dev/null >/dev/null 2>&1 &
}

# --- Disk -------------------------------------------------------------------
read -r dtotal davail <<EOF
$(df -k / | awk 'NR==2{print $2, $4}')
EOF
gfree=$((davail / 1048576))
sev=ok; [ "$gfree" -lt 40 ] && sev=warn; [ "$gfree" -lt 15 ] && sev=crit
row disk $sev "💽 Disk $(hk "$davail") free of $(hk "$dtotal")" system-data-report

# --- Memory -----------------------------------------------------------------
lvl=$(sysctl -n kern.memorystatus_level 2>/dev/null || echo 100)
swap=$(sysctl -n vm.swapusage 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="used") {v=$(i+2); sub(/M$/,"",v); printf "%.1f", v/1024}}')
sev=ok; [ "$lvl" -lt 20 ] && sev=warn; [ "$lvl" -lt 10 ] && sev=crit
row memory $sev "🧠 Memory ${lvl}% available · swap ${swap:-0} GB" top-processes

# --- Battery ----------------------------------------------------------------
bat=$(ioreg -rn AppleSmartBattery 2>/dev/null)
if [ -n "$bat" ]; then
  key() { echo "$bat" | awk -F' = ' -v k="\"$1\"" '$1 ~ k"$" {gsub(/ /,"",$1); print $2; exit}'; }
  cycles=$(key CycleCount); raw=$(key AppleRawMaxCapacity); design=$(key DesignCapacity)
  # Apple's "Maximum Capacity" (what Settings > Battery shows), not the raw gauge ratio.
  sp=$(system_profiler SPPowerDataType 2>/dev/null)
  health=$(echo "$sp" | awk -F': ' '/Maximum Capacity/{gsub(/%/,"",$2); print $2; exit}')
  cond=$(echo "$sp" | awk -F': ' '/Condition/{print $2; exit}')
  line=$(pmset -g batt | awk -F'\t' 'NR==2{print $2}')
  pct=$(echo "$line" | awk -F';' '{gsub(/ /,"",$1); print $1}')
  st=$(echo "$line" | awk -F';' '{gsub(/^ /,"",$2); print $2}')
  left=$(echo "$line" | awk -F';' '{print $3}' | grep -oE '[0-9]+:[0-9]+' | head -1)
  txt="🔋 Battery $pct · $st"
  [ -n "$left" ] && [ "$left" != "0:00" ] && txt="$txt, $left left"
  [ -n "$health" ] && txt="$txt · max capacity ${health}% · $cycles cycles"
  [ -n "$cond" ] && [ "$cond" != "Normal" ] && txt="$txt · $cond"
  sev=ok; [ -n "$health" ] && [ "$health" -lt 80 ] && sev=warn
  [ -n "$cond" ] && [ "$cond" != "Normal" ] && sev=warn
  p=${pct%\%}; [ "$st" = "discharging" ] && [ "${p:-100}" -lt 15 ] && sev=warn
  row battery $sev "$txt" battery
fi

# --- NAS --------------------------------------------------------------------
if ! nas_configured; then :
elif nas_mounted; then
  nfree=$(with_timeout 3 df -k "$NAS_MOUNT" 2>/dev/null | awk 'NR==2{print $4}')
  if [ -n "$nfree" ]; then row nas ok "📁 NAS mounted · $(hk "$nfree") free" open-photography
  else row nas warn "📁 NAS mounted but not answering" unmount-nas; fi
else
  row nas info "📁 NAS not mounted · click to mount" mount-nas
fi

# --- Lightroom catalogue backup ---------------------------------------------
if nas_configured && [ -f "$LR_CATALOG" ]; then
  stamp="$STATE/lr-backup-last"
  if [ ! -f "$stamp" ]; then
    row lightroom warn "📸 Lightroom catalogue has never been backed up · click to back up" backup-lightroom-catalogue
  else
    last=$(cat "$stamp"); age=$(( (NOW - last) / 86400 ))
    cat_m=$(stat -f %m "$LR_CATALOG")
    if [ "$cat_m" -gt "$last" ] && [ "$age" -ge "$LR_BACKUP_WARN_DAYS" ]; then
      row lightroom warn "📸 Lightroom catalogue last backed up ${age} days ago" backup-lightroom-catalogue
    else
      row lightroom ok "📸 Lightroom catalogue backed up $(ago $((NOW - last))) ago" backup-lightroom-catalogue
    fi
  fi
fi

# --- netlog -----------------------------------------------------------------
if [ -f "$NETLOG_DIR/state/last" ]; then
  age=$((NOW - $(cat "$NETLOG_DIR/state/last")))
  today=$(date +%F)
  read -r tot inet <<EOF
$(tail -n 1600 "$NETLOG_DIR/data/usage.csv" 2>/dev/null | awk -F, -v d="$today" 'index($1,d)==1{t+=$5+$6; x=($13+$14)-($9+$10)-($11+$12); if (x>0) i+=x} END{printf "%.1f %.1f", t/1e9, i/1e9}')
EOF
  if [ "$age" -gt 1800 ]; then row netlog warn "🌐 netlog stopped · last sample $(ago "$age") ago" netlog-today
  else row netlog info "🌐 Internet today ${inet} GB (netlog)" netlog-today; fi
fi

# --- Time Machine -----------------------------------------------------------
if tmutil destinationinfo 2>/dev/null | grep -q '^Name'; then
  lb=$(tmutil latestbackup 2>/dev/null | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}' | tail -1)
  if [ -n "$lb" ]; then
    t=$(date -j -f %Y-%m-%d-%H%M%S "$lb" +%s 2>/dev/null || echo 0); d=$(( (NOW - t) / 86400 ))
    sev=ok; [ "$d" -ge 7 ] && sev=warn
    row timemachine $sev "🕰 Time Machine last backup $(ago $((NOW - t))) ago" time-machine-backup
  else
    row timemachine info "🕰 Time Machine set up, no backup found yet" time-machine-backup
  fi
else
  row timemachine info "🕰 Time Machine not set up" ""
fi

# --- Local services ---------------------------------------------------------
svc=""
pgrep -f 'postgresql@17/bin/postgres' >/dev/null && svc="$svc · Postgres 17"
pgrep -f 'postgresql@16/bin/postgres' >/dev/null && svc="$svc · Postgres 16"
pgrep -x com.docker.backend >/dev/null && svc="$svc · Docker"
curl -s -m 1 -o /dev/null http://127.0.0.1:1234/v1/models 2>/dev/null && svc="$svc · LM Studio server"
svc=${svc# · }
if [ -n "$svc" ] || brew_opt postgresql@17 || brew_opt postgresql@16 || have_docker || have_lmstudio; then
  row services info "🛠 Dev services running: ${svc:-none}" ""
fi

# --- Updates (cached) -------------------------------------------------------
have_brew && bg_cache brew-outdated 21600 brew outdated --quiet
bg_cache macos-updates 43200 softwareupdate -l
bo=""; have_brew && [ -f "$STATE/brew-outdated" ] && bo=$(grep -c . "$STATE/brew-outdated")
mu=""; [ -f "$STATE/macos-updates" ] && mu=$(grep -c '^\* Label:' "$STATE/macos-updates")
if [ -n "$bo$mu" ]; then
  txt="⬆️ Updates:"
  [ -n "$bo" ] && txt="$txt Homebrew $bo outdated${mu:+ ·}"
  [ -n "$mu" ] && { [ "$mu" -gt 0 ] && txt="$txt macOS $mu available" || txt="$txt macOS up to date"; }
  if have_brew; then row updates info "$txt" brew-outdated; else row updates info "$txt" macos-updates; fi
fi

# --- Keep awake -------------------------------------------------------------
if [ -f "$STATE/caffeinate.pid" ] && kill -0 "$(cat "$STATE/caffeinate.pid")" 2>/dev/null; then
  row awake info "☕ Keeping the Mac awake · click to stop" keep-awake
  echo "badge=☕"
fi

# --- Extra rows from status.d (hotspot guard, SSD sync, netgate…) ----------
for f in "$TOOLBOX_DIR"/status.d/*.sh; do
  [ -f "$f" ] && with_timeout 5 /bin/bash "$f" 2>/dev/null
done
exit 0
