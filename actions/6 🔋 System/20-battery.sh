#!/bin/bash
# title: Battery details
# output: window
# when: pmset -g batt | grep -q InternalBattery
pmset -g batt | tail -n +2
b=$(ioreg -rn AppleSmartBattery)
k() { echo "$b" | awk -F' = ' -v k="\"$1\"" '$1 ~ k"$" {print $2; exit}'; }
raw=$(k AppleRawMaxCapacity); des=$(k DesignCapacity)
echo
echo "Cycle count:      $(k CycleCount)"
sp=$(system_profiler SPPowerDataType 2>/dev/null)
echo "Maximum capacity: $(echo "$sp" | awk -F': ' '/Maximum Capacity/{print $2; exit}')  (as shown in Settings > Battery)"
echo "Condition:        $(echo "$sp" | awk -F': ' '/Condition/{print $2; exit}')"
echo "Raw gauge:        $raw mAh of $des mAh design (Apple adjusts this before showing it)"
echo "Temperature:      $(echo "$(k Temperature)" | awk '{printf "%.1f °C", $1/100}')"
echo
echo "Sleep settings:"; pmset -g | grep -E ' (sleep|displaysleep|lowpowermode|powernap) '
echo
echo "Apps preventing sleep:"; pmset -g assertions | awk '/PreventUserIdleSystemSleep named|PreventUserIdleDisplaySleep named/' | sed 's/^ */  /' | head -10
