#!/bin/zsh
# ai-executive-assistant — hourly ensure loop with a completeness gate.
#
# The scheduled entry point. run.sh does one gather; this decides WHETHER and WHEN
# to send what it produced. Core rule: never push a brief just because it's a
# scheduled hour — only once Gmail + calendar (+ WhatsApp, with a noon relaxation)
# are confirmed complete for today. If the machine was asleep, the next hourly
# StartCalendarInterval slot fires on wake and this loop catches up.
#
# Test-only overrides, never used by the scheduled job:
#   SKIP_GATHER=1            evaluate the gate against today's EXISTING brief +
#                            status.json instead of gathering fresh. Defeats the
#                            "brief is current when it sends" property — testing only.
#   ENSURE_HOUR_OVERRIDE=13  make the gate reason as if it were that hour, so the
#                            noon relaxation branch can be exercised on demand.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

SELF="$(cd "$(dirname "$0")" && pwd)"
cd "$SELF" || exit 1
source "$SELF/config.sh"

TODAY="$(date +%F)"
HOUR="${ENSURE_HOUR_OVERRIDE:-$(date +%H)}"
STATE_DIR="$SELF/state"
LOG="$SELF/runs.log"
mkdir -p "$STATE_DIR" "$SELF/briefs"

log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') ensure.sh — $1" >> "$LOG"
}

PUSHED_MARKER="$STATE_DIR/pushed-${TODAY}"
FILED_MARKER="$STATE_DIR/filed-${TODAY}"
GATHER_MARKER="$STATE_DIR/gathered-${TODAY}-${HOUR}"
STATUS_FILE="$SELF/briefs/BRIEF-${TODAY}.status.json"
BRIEF_FILE="$SELF/briefs/BRIEF-${TODAY}.md"

# Already delivered today (real push, or file-only mode already filed) — nothing to do.
if [[ -f "$PUSHED_MARKER" ]]; then
  log "SKIP already-pushed"
  exit 0
fi

if [[ -f "$FILED_MARKER" ]]; then
  log "SKIP already-filed (telegram not configured, file-only for today)"
  exit 0
fi

# Best-effort: make sure Beeper is up so WhatsApp context has a chance to be
# available to the gather. Harmless if it's already running or not installed.
if [[ "$BEEPER_CONTEXT" == "1" ]]; then
  open -ga Beeper 2>/dev/null
  sleep 25
fi

if [[ "$SKIP_GATHER" == "1" ]]; then
  log "TEST MODE: SKIP_GATHER=1 — evaluating gate against existing brief/status.json, no gather run"
elif [[ -f "$GATHER_MARKER" ]]; then
  log "already gathered this hour (${HOUR}:00) — not re-running claude, re-evaluating gate on existing brief"
else
  log "gathering (invoking run.sh)"
  ./run.sh
  touch "$GATHER_MARKER"
fi

if [[ ! -f "$STATUS_FILE" ]]; then
  log "HOLD incomplete: no status.json for ${TODAY}"
  exit 0
fi

if [[ ! -f "$BRIEF_FILE" ]]; then
  log "HOLD incomplete: no brief file for ${TODAY}"
  exit 0
fi

# Crude single-line JSON field reader — avoids a jq dependency, since jq may live
# outside the locked-down PATH these scripts run under.
read_status_field() {
  grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" "$STATUS_FILE" | sed -E 's/.*:[[:space:]]*"([^"]*)"/\1/'
}

GMAIL_STATUS="$(read_status_field gmail)"
CALENDAR_STATUS="$(read_status_field calendar)"
WHATSAPP_STATUS="$(read_status_field whatsapp)"

if [[ "$GMAIL_STATUS" != "ok" ]]; then
  log "HOLD incomplete: gmail=${GMAIL_STATUS:-missing}"
  exit 0
fi

if [[ "$CALENDAR_STATUS" != "ok" ]]; then
  log "HOLD incomplete: calendar=${CALENDAR_STATUS:-missing}"
  exit 0
fi

if [[ "$HOUR" -lt 12 ]]; then
  if [[ "$WHATSAPP_STATUS" != "ok" ]]; then
    log "HOLD incomplete: whatsapp=${WHATSAPP_STATUS:-missing} (required before 12:00)"
    exit 0
  fi
else
  if [[ "$WHATSAPP_STATUS" != "ok" && "$WHATSAPP_STATUS" != "unavailable" ]]; then
    log "HOLD incomplete: whatsapp=${WHATSAPP_STATUS:-missing}"
    exit 0
  fi
  if [[ "$WHATSAPP_STATUS" == "unavailable" ]]; then
    NEEDLE="WhatsApp context unavailable today — Beeper wasn't reachable."
    if ! grep -qF "$NEEDLE" "$BRIEF_FILE"; then
      log "appending missing WhatsApp-unavailable line to brief before push"
      printf '\n%s\n' "$NEEDLE" >> "$BRIEF_FILE"
    fi
  fi
fi

log "gate passed (gmail=ok calendar=ok whatsapp=${WHATSAPP_STATUS}, hour=${HOUR}) — pushing"

./push.sh "$BRIEF_FILE"
PUSH_STATUS=$?

if [[ $PUSH_STATUS -ne 0 ]]; then
  log "HOLD incomplete: push failed (exit ${PUSH_STATUS})"
else
  # push.sh exits 0 for BOTH "actually sent" and "skipped, not configured" (per spec:
  # not-configured is not an error). Disambiguate from its own log line rather than
  # the exit code.
  LAST_PUSH_LOG="$(grep 'push.sh —' "$LOG" | tail -1)"
  if [[ "$LAST_PUSH_LOG" == *"not configured"* ]]; then
    touch "$FILED_MARKER"
    log "FILED (telegram not configured, file-only for today — next configured run delivers)"
  else
    touch "$PUSHED_MARKER"
    log "PUSHED"
  fi
fi

exit 0
