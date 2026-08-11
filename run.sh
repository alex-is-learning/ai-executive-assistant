#!/bin/zsh
# ai-executive-assistant — the inner "do one gather" call.
#
# Invokes the headless watcher against the principal's account, READ-ONLY, enforced
# by --allowedTools + --permission-mode default (see README, "What the allowlist
# actually enforces" — the second flag is the one that makes the first one real).
#
# Not the scheduled entry point — that's ensure.sh, which decides whether what this
# produced is complete enough to send. Run this directly only to debug the watcher.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

SELF="$(cd "$(dirname "$0")" && pwd)"
cd "$SELF" || exit 1
source "$SELF/config.sh"

TODAY="$(date +%Y-%m-%d)"
DAY_OF_WEEK="$(date +%A)"
mkdir -p "$(dirname "$RUN_LOG")" "$SELF/briefs"

PROMPT="$(sed \
  -e "s/{{TODAY}}/${TODAY}/g" \
  -e "s/{{DAY_OF_WEEK}}/${DAY_OF_WEEK}/g" \
  -e "s/{{PRINCIPAL_NAME}}/${PRINCIPAL_NAME}/g" \
  -e "s/{{WORKSPACE_MCP}}/${WORKSPACE_MCP}/g" \
  -e "s|{{REPO_DIR}}|${SELF}|g" \
  "$SELF/prompts/watcher.md")"

# The allowlist. Every entry is read-only. Adding a capability here is a deliberate
# act — never widen this by habit, and never add a send/draft/label/modify/delete or
# calendar-write tool.
typeset -a TOOLS
TOOLS=(
  "mcp__${WORKSPACE_MCP}__search_gmail_messages"
  "mcp__${WORKSPACE_MCP}__get_gmail_message_content"
  "mcp__${WORKSPACE_MCP}__get_gmail_messages_content_batch"
  "mcp__${WORKSPACE_MCP}__get_events"
  "mcp__${WORKSPACE_MCP}__list_calendars"
  "Read" "Write" "Edit"
)

if [[ "$BEEPER_CONTEXT" == "1" ]]; then
  TOOLS+=(
    "mcp__beeper__search_chats"
    "mcp__beeper__get_chat"
    "mcp__beeper__list_messages"
    "mcp__beeper__search_messages"
    "mcp__beeper__get_accounts"
  )
fi

{
  echo "=== $(date '+%Y-%m-%d %H:%M:%S') — run.sh start (day: ${DAY_OF_WEEK}) ==="

  claude -p --model "$MODEL" \
    --permission-mode default \
    --allowedTools "${TOOLS[@]}" \
    -- "$PROMPT" &
  CLAUDE_PID=$!

  ELAPSED=0
  while kill -0 "$CLAUDE_PID" 2>/dev/null; do
    sleep 5
    ELAPSED=$((ELAPSED + 5))
    if [[ $ELAPSED -ge $TIMEOUT_S ]]; then
      echo "TIMEOUT after ${TIMEOUT_S}s — killing claude (pid $CLAUDE_PID)"
      kill -9 "$CLAUDE_PID" 2>/dev/null
      break
    fi
  done
  wait "$CLAUDE_PID" 2>/dev/null
  STATUS=$?

  echo "=== $(date '+%Y-%m-%d %H:%M:%S') — run.sh end (exit $STATUS) ==="
} >> "$RUN_LOG" 2>&1

exit $STATUS
