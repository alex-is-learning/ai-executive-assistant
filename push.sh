#!/bin/zsh
# ai-executive-assistant — Telegram push.
#
# Sends a brief as a Telegram message (parse_mode=HTML: bold section headers with
# emoji, bullet dots, italic coverage footer — see format-telegram.py). Reads
# credentials from $CONFIG_DIR/secrets.env, which lives outside the repo and is
# never committed. If the HTML send comes back non-ok, retries once as plain text
# so delivery never breaks on a formatting edge case.
#
# Usage: ./push.sh <brief-file>
#
# Exit codes: 0 = handled (actually sent, OR skipped because Telegram isn't
#             configured yet — pre-setup mode is not an error, by design).
#             1 = a real error (no brief file given, brief missing/empty, send
#             failed on both HTML and the plain-text fallback).
# Callers that need sent-vs-skipped (ensure.sh) read this script's own runs.log
# line text, not the exit code.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

SELF="$(cd "$(dirname "$0")" && pwd)"
cd "$SELF" || exit 1
source "$SELF/config.sh"

SECRETS="$CONFIG_DIR/secrets.env"
LOG="$SELF/runs.log"
BRIEF_FILE="$1"

log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') push.sh — $1" >> "$LOG"
}

if [[ -z "$BRIEF_FILE" ]]; then
  log "error: no brief file given"
  exit 1
fi

if [[ ! -f "$SECRETS" ]]; then
  log "push skipped: telegram not configured (no secrets.env — run ./setup-telegram.sh)"
  exit 0
fi

source "$SECRETS"

if [[ -z "$TELEGRAM_BOT_TOKEN" || -z "$TELEGRAM_CHAT_ID" ]]; then
  log "push skipped: telegram not configured (secrets.env missing TELEGRAM_BOT_TOKEN/TELEGRAM_CHAT_ID)"
  exit 0
fi

if [[ ! -f "$BRIEF_FILE" ]]; then
  log "error: brief file not found: $BRIEF_FILE"
  exit 1
fi

TEXT="$(cat "$BRIEF_FILE")"
RESPONSE_FILE="$(mktemp -t ai-ea-telegram-response)"
CHUNK_SIZE=4000

if [[ ${#TEXT} -eq 0 ]]; then
  log "error: brief file is empty: $BRIEF_FILE"
  exit 1
fi

send_chunk() {
  local chunk="$1"
  local parse_mode="$2"
  if [[ -n "$parse_mode" ]]; then
    curl -s -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
      --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
      --data-urlencode "text=${chunk}" \
      --data-urlencode "parse_mode=${parse_mode}" \
      -o "$RESPONSE_FILE"
  else
    curl -s -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
      --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
      --data-urlencode "text=${chunk}" \
      -o "$RESPONSE_FILE"
  fi
  grep -q '"ok":true' "$RESPONSE_FILE"
}

# Chunk on line boundaries only, so an open HTML tag (which always opens and closes
# on the same line — see format-telegram.py) is never split across two messages.
# Writes into the global HTML_CHUNKS array directly rather than round-tripping
# through stdout, which would re-split multi-line chunks on their own newlines.
typeset -a HTML_CHUNKS
chunk_by_lines() {
  local text="$1"
  local size="$2"
  local -a lines
  local current="" line candidate
  lines=("${(@f)text}")
  HTML_CHUNKS=()
  for line in "${lines[@]}"; do
    if [[ -n "$current" ]]; then
      candidate="${current}"$'\n'"${line}"
    else
      candidate="$line"
    fi
    if [[ ${#candidate} -gt $size && -n "$current" ]]; then
      HTML_CHUNKS+=("$current")
      current="$line"
    else
      current="$candidate"
    fi
  done
  [[ -n "$current" ]] && HTML_CHUNKS+=("$current")
}

HTML_TEXT="$(python3 "$SELF/format-telegram.py" "$BRIEF_FILE" 2>>"$LOG")"

if [[ -n "$HTML_TEXT" ]]; then
  chunk_by_lines "$HTML_TEXT" "$CHUNK_SIZE"
  FAILED=0
  for CHUNK in "${HTML_CHUNKS[@]}"; do
    if ! send_chunk "$CHUNK" "HTML"; then
      FAILED=1
      break
    fi
  done
  if [[ $FAILED -eq 0 ]]; then
    log "sent brief via telegram (HTML, ${#HTML_TEXT} chars, ${#HTML_CHUNKS[@]} message(s))"
    rm -f "$RESPONSE_FILE"
    exit 0
  fi
  log "HTML send failed (response in $RESPONSE_FILE) — retrying once as plain text"
else
  log "format-telegram.py produced no output — falling back to plain text"
fi

OFFSET=0
LEN=${#TEXT}
FAILED=0
while [[ $OFFSET -lt $LEN ]]; do
  CHUNK="${TEXT:$OFFSET:$CHUNK_SIZE}"
  if ! send_chunk "$CHUNK" ""; then
    FAILED=1
    break
  fi
  OFFSET=$((OFFSET + CHUNK_SIZE))
done

if [[ $FAILED -eq 1 ]]; then
  log "error: telegram send failed on both HTML and plain-text fallback, response in $RESPONSE_FILE"
  exit 1
fi

log "sent brief via telegram (plain-text fallback, ${LEN} chars, $(( (LEN / CHUNK_SIZE) + 1 )) message(s))"
rm -f "$RESPONSE_FILE"
exit 0
