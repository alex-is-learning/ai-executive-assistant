#!/bin/zsh
# ai-executive-assistant — install the two launchd jobs.
# Substitutes this repo's absolute path into the plist templates, writes them to
# ~/Library/LaunchAgents/, and loads them. Re-run after moving the repo.
SELF="$(cd "$(dirname "$0")" && pwd)"
AGENTS="$HOME/Library/LaunchAgents"
mkdir -p "$AGENTS"

for NAME in com.example.ai-ea com.example.ai-ea-watchdog; do
  DEST="$AGENTS/${NAME}.plist"
  sed -e "s|__REPO_DIR__|${SELF}|g" -e "s|__HOME__|${HOME}|g" \
    "$SELF/launchd/${NAME}.plist" > "$DEST"
  launchctl unload "$DEST" 2>/dev/null
  launchctl load "$DEST" && echo "loaded ${NAME}"
done
