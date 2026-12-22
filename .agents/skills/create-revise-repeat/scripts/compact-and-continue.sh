#!/usr/bin/env bash
# compact-and-continue.sh PANE SESSION_FILE PROMPT_FILE
# Drives the omp session shown in Tern pane PANE from outside: once the pane is idle it types
# /compact, waits for the session file to record the compaction, then types the one-line prompt
# in PROMPT_FILE. Run it through launch-compact.sh, which detaches it from the harness.
#
# Preconditions: PANE runs the omp session whose transcript is SESSION_FILE; PROMPT_FILE holds one
# non-empty line; TERN_PANE_SOCKET (and TERN_WINDOW_KEY if the pane is in another window) reach the
# pane's daemon; jq is installed. TERN overrides the tern binary.
# Exit status: 0 compacted and the prompt was recorded; 2 bad arguments (nothing typed);
# 3 no compaction was recorded (the prompt is still sent, so work continues);
# 4 the prompt was typed but the session never recorded it.
set -euo pipefail

[[ $# -eq 3 ]] || { echo "usage: $0 PANE SESSION_FILE PROMPT_FILE" >&2; exit 2; }
pane=$1 session=$2 prompt_file=$3
tern=${TERN:-$HOME/.local/opt/tern/tern}
idle_ms=${IDLE_MS:-20000}
compact_timeout=${COMPACT_TIMEOUT:-1800}

say() { printf '%s %s\n' "$(date +%T)" "$*"; }
die() { say "$2"; exit "$1"; }

[[ -x $tern ]] || die 2 "no tern binary at $tern"
[[ -f $session ]] || die 2 "no session file at $session"
[[ -s $prompt_file && $(wc -l <"$prompt_file") -le 1 ]] || die 2 "prompt must be one non-empty line"
prompt=$(<"$prompt_file")

# How many compactions the transcript records. A screen scrape cannot tell: the screen is redrawn
# after compacting, and earlier messages can contain the summary's own heading.
compactions() { jq -rR 'fromjson? | select(.type == "compaction") | .id' "$session" | wc -l; }
# Whether the transcript holds a user message that contains the prompt.
recorded() {
  jq -rR --arg p "$prompt" 'fromjson? | select(.type == "message" and .message.role == "user")
    | .message.content | if type == "string" then . else map(.text? // "") | join("") end
    | select(contains($p)) | "yes"' "$session" | grep -q yes
}
# A running omp turn animates its spinner, so a still screen means omp is waiting for input.
wait_idle() { "$tern" wait "$pane" --until "idle=$1" --timeout "$2"; }
# Enter goes separately, after the text has landed in the input box.
submit() { "$tern" send "$pane" text "$1"; sleep 2; "$tern" send "$pane" keys Enter; }

say "waiting for pane $pane to be idle for ${idle_ms}ms"
wait_idle "$idle_ms" 7200
before=$(compactions)
say "sending /compact ($before compactions recorded so far)"
submit "/compact"

deadline=$((SECONDS + compact_timeout))
status=0
while (($(compactions) <= before)); do
  if ((SECONDS >= deadline)); then
    say "no compaction recorded after ${compact_timeout}s; sending the prompt anyway"
    status=3
    break
  fi
  sleep 5
done
((status)) || say "compaction recorded"
wait_idle "$idle_ms" 1800

say "sending the prompt"
submit "$prompt"
for _ in $(seq 24); do
  recorded && { say "prompt recorded; done (status $status)"; exit "$status"; }
  sleep 5
done
die 4 "the session never recorded the prompt"
