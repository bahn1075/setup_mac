#!/usr/bin/env bash

################################################################################
# iMonClientSVC CPU Watchdog
# Description: The corporate iMonTOP agent (Gytni) has a recurring bug where a
#   self-respawned instance escapes launchd tracking and spins on stale events
#   at 100%+ CPU indefinitely (observed 2026-07-06 and 2026-07-26).
#   This watchdog samples its CPU twice; if both samples exceed THRESHOLD it
#   kills the process. launchd (com.gytni.imontop.svc, RunAtLoad + spawn
#   scheduled) respawns a healthy instance automatically.
# Runs as: root LaunchDaemon (com.cozy.imontop-watchdog), daily 00:00 / 12:00
# Log: /var/log/imontop-watchdog.log
# Updated: 2026-07-29
################################################################################

set -uo pipefail

TARGET="iMonClientSVC"
THRESHOLD=90      # %CPU; healthy agent idles below 1%, rogue runs 100-500%
SAMPLE_GAP=20     # seconds between the two samples
LOG="/var/log/imontop-watchdog.log"

log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

# Keep the log itself from becoming a grow-only file (cap ~1MB)
if [ -f "$LOG" ] && [ "$(stat -f%z "$LOG" 2>/dev/null || echo 0)" -gt 1048576 ]; then
  tail -n 500 "$LOG" > "${LOG}.tmp" && mv "${LOG}.tmp" "$LOG"
fi

pids="$(pgrep -x "$TARGET" || true)"
if [ -z "$pids" ]; then
  log "no $TARGET process found"
  exit 0
fi

for pid in $pids; do
  c1="$(ps -p "$pid" -o %cpu= 2>/dev/null | tr -d ' ')"
  if [ -z "$c1" ]; then
    log "pid $pid exited before sampling"
    continue
  fi
  sleep "$SAMPLE_GAP"
  c2="$(ps -p "$pid" -o %cpu= 2>/dev/null | tr -d ' ')"
  if [ -z "$c2" ]; then
    log "pid $pid exited during sampling"
    continue
  fi

  i1="${c1%.*}"; i2="${c2%.*}"
  if [ "${i1:-0}" -ge "$THRESHOLD" ] && [ "${i2:-0}" -ge "$THRESHOLD" ]; then
    log "pid $pid cpu ${c1}% / ${c2}% (both >= ${THRESHOLD}%) - sending SIGTERM"
    kill "$pid" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      kill -0 "$pid" 2>/dev/null || break
      sleep 1
    done
    if kill -0 "$pid" 2>/dev/null; then
      log "pid $pid survived SIGTERM - sending SIGKILL"
      kill -9 "$pid" 2>/dev/null || true
    fi
    sleep 5
    newpids="$(pgrep -x "$TARGET" | tr '\n' ' ' || true)"
    log "killed pid $pid; current $TARGET pid(s): ${newpids:-none yet (launchd respawns on schedule)}"
  else
    log "pid $pid cpu ${c1}% / ${c2}% - below threshold, OK"
  fi
done
