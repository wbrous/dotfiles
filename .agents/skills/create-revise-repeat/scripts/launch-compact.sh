#!/usr/bin/env bash
# launch-compact.sh PROMPT_FILE
# Starts compact-and-continue.sh for the omp session this shell belongs to, as a transient systemd
# user unit, so it survives the turn and the compaction. Run it as the LAST action of a turn.
#
# Preconditions: called from an omp bash tool inside a Tern pane (TERN_PANE, TERN_PANE_SOCKET and
# PI_SESSION_FILE set); no background job or service of the session is still running.
# Prints the unit name and the log path. Exits nonzero, starting nothing, when a precondition fails.
set -euo pipefail

[[ $# -eq 1 && -s $1 ]] || { echo "usage: $0 PROMPT_FILE (non-empty)" >&2; exit 2; }
: "${TERN_PANE:?not inside a Tern pane: nothing can type into this session}"
: "${TERN_PANE_SOCKET:?TERN_PANE_SOCKET is not set}"
: "${PI_SESSION_FILE:?PI_SESSION_FILE is not set: not an omp tool shell}"

here=$(dirname "$(readlink -f "$0")")
prompt=$(readlink -f "$1")
state=${XDG_STATE_HOME:-$HOME/.local/state}/omp-compact
mkdir -p "$state"
unit=omp-compact-$(date +%Y%m%d-%H%M%S)
log=$state/$unit.log

systemd-run --user --collect --quiet --unit "$unit" \
  --property "StandardOutput=append:$log" --property "StandardError=append:$log" \
  --setenv=TERN_PANE_SOCKET="$TERN_PANE_SOCKET" --setenv=TERN_WINDOW_KEY="${TERN_WINDOW_KEY:-}" --setenv=PATH="$PATH" \
  --setenv=IDLE_MS="${IDLE_MS:-20000}" --setenv=COMPACT_TIMEOUT="${COMPACT_TIMEOUT:-1800}" \
  "$here/compact-and-continue.sh" "$TERN_PANE" "$PI_SESSION_FILE" "$prompt"
echo "unit: $unit"
echo "log:  $log"
