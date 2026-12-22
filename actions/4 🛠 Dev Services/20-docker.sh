#!/bin/bash
# title: Docker Desktop
# output: notify
# state: pgrep -x com.docker.backend
# when: have_docker
if pgrep -x com.docker.backend >/dev/null; then osascript -e 'quit app "Docker"' && echo "Docker quitting"
else open -a Docker && echo "Docker starting"; fi
