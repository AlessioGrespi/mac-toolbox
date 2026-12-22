#!/bin/bash
# title: Flush DNS cache
# output: notify
# admin: yes
dscacheutil -flushcache && killall -HUP mDNSResponder && echo "DNS cache flushed"
