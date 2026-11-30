#!/bin/sh
# Usage: loopback.sh SOURCE
#
# Leaves the sound server with exactly one module-loopback feeding the newest
# doubletake output from SOURCE (a PulseAudio source name), or with none when
# SOURCE is empty. Every loopback into a doubletake output is removed first,
# so repeated runs, widget reloads and daemon restarts can never stack
# loopbacks (stacked loopbacks add up and clip).
#
# Exit status: 0 on success; 1 when SOURCE is set but no doubletake output exists.
set -eu

source_name=$1
modules=$(pactl list short modules)

printf '%s\n' "$modules" \
  | awk -F'\t' '$2 == "module-loopback" && $3 ~ /sink=doubletake/ { print $1 }' \
  | while read -r id; do
      # The module may already be gone together with its sink.
      pactl unload-module "$id" 2>/dev/null || true
    done

[ -n "$source_name" ] || exit 0

# The running daemon's output is the newest; older ones are leftovers.
sink=$(printf '%s\n' "$modules" | grep module-null-sink | grep -o 'sink_name=doubletake[A-Za-z0-9_]*' | tail -1 | cut -d= -f2) || true
if [ -z "$sink" ]; then
  echo "no doubletake output to loop $source_name into" >&2
  exit 1
fi

pactl load-module module-loopback "source=\"$source_name\"" "sink=$sink" latency_msec=20 >/dev/null
