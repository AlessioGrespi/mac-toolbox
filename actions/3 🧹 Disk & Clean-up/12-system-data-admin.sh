#!/bin/bash
# title: Clean up system snapshots & logs (admin)
# output: window
# admin: yes
# confirm: Deletes local APFS snapshots, crash reports and old system logs. Needs your password. Continue?
before=$(df -k / | awk 'NR==2{print $4}')
echo "== Local APFS snapshots"
tmutil listlocalsnapshots / 2>/dev/null | grep com.apple || echo "  none"
tmutil thinlocalsnapshots / 999999999999 4 2>&1 | tail -1
echo "== Crash reports"
rm -rf /Library/Logs/DiagnosticReports/* 2>/dev/null && echo "  cleared"
echo "== System logs older than 14 days"
find /private/var/log -type f \( -name '*.gz' -o -name '*.bz2' \) -mtime +14 -delete 2>/dev/null && echo "  removed old rotated logs"
after=$(df -k / | awk 'NR==2{print $4}')
echo; echo "Freed about $(( (after > before ? after - before : 0) / 1024 )) MB"
