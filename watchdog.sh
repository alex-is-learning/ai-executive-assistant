#!/bin/zsh
# ai-executive-assistant — run-reliability watchdog.
#
# The thing that matters is whether today's brief actually got PUSHED
# (state/pushed-<date>), not just gathered — a brief can sit gathered-but-held all
# day if the completeness gate never passed, and nothing else would tell you.
#
# - Telegram configured (secrets.env exists): pass only if state/pushed-<date> exists.
# - Telegram NOT configured yet (file-only mode): fall back to brief file (or
#   state/filed-<date>) present + a runs.log line dated today, since there is
#   nothing to "push" yet.
#
# Not OK → macOS notification + a MISSED line in runs.log. OK → silent pass.
#
# Testability: WATCHDOG_DATE=YYYY-MM-DD checks a date other than today (e.g.
# tomorrow, to prove the failure path fires without waiting for a real miss).
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

SELF="$(cd "$(dirname "$0")" && pwd)"
cd "$SELF" || exit 1
source "$SELF/config.sh"

CHECK_DATE="${WATCHDOG_DATE:-$(date +%F)}"
BRIEF_FILE="$SELF/briefs/BRIEF-${CHECK_DATE}.md"
PUSHED_MARKER="$SELF/state/pushed-${CHECK_DATE}"
FILED_MARKER="$SELF/state/filed-${CHECK_DATE}"
SECRETS="$CONFIG_DIR/secrets.env"
RUNS_LOG="$SELF/runs.log"

notify() {
  osascript -e "display notification \"$1\" with title \"EA watchdog\"" 2>/dev/null
}

if [[ -f "$SECRETS" ]]; then
  if [[ -f "$PUSHED_MARKER" ]]; then
    exit 0
  fi
  notify "No brief pushed today — ensure.sh may be holding on an incomplete gate, or the machine was off. Check runs.log."
  echo "${CHECK_DATE} — MISSED — pushed_marker=0 (telegram configured)" >> "$RUNS_LOG"
  exit 1
fi

BRIEF_OK=0
[[ -f "$BRIEF_FILE" || -f "$FILED_MARKER" ]] && BRIEF_OK=1

LOG_OK=0
if [[ -f "$RUNS_LOG" ]]; then
  LAST_LINE="$(tail -n 1 "$RUNS_LOG")"
  [[ "$LAST_LINE" == "${CHECK_DATE}"* ]] && LOG_OK=1
fi

if [[ $BRIEF_OK -eq 1 && $LOG_OK -eq 1 ]]; then
  exit 0
fi

notify "No brief today — ensure.sh may have failed or the machine was off. Run ${SELF}/ensure.sh manually."
echo "${CHECK_DATE} — MISSED — brief_exists=${BRIEF_OK} runs_log_today=${LOG_OK} (telegram not configured)" >> "$RUNS_LOG"

exit 1
