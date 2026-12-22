#!/bin/bash
# title: What's using CPU / memory
# output: window
echo "== Memory pressure"; memory_pressure 2>/dev/null | tail -1
echo; echo "== Top CPU"
ps -Ao pid,pcpu,rss,comm -r | head -11 | awk 'NR==1{printf "%7s %6s %9s  %s\n","PID","CPU%","MEM","APP"; next} {n=$4; for(i=5;i<=NF;i++) n=n" "$i; sub(/.*\//,"",n); printf "%7s %6s %7.0f MB  %s\n",$1,$2,$3/1024,n}'
echo; echo "== Top memory"
ps -Ao pid,pcpu,rss,comm -m | head -11 | awk 'NR==1{printf "%7s %6s %9s  %s\n","PID","CPU%","MEM","APP"; next} {n=$4; for(i=5;i<=NF;i++) n=n" "$i; sub(/.*\//,"",n); printf "%7s %6s %7.0f MB  %s\n",$1,$2,$3/1024,n}'
