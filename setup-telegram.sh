#!/bin/zsh
# ai-executive-assistant — one-time interactive Telegram setup. Run manually:
#   ./setup-telegram.sh
# Prompts for the bot token (from @BotFather), walks through creating the group and
# adding the bot, auto-discovers the group chat_id via getUpdates, writes both to
# $CONFIG_DIR/secrets.env (mkdir -p, chmod 600), and sends a test message.
# Never writes the token anywhere inside this repo.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

SELF="$(cd "$(dirname "$0")" && pwd)"
source "$SELF/config.sh"

SECRETS="$CONFIG_DIR/secrets.env"

echo "=== ai-executive-assistant — Telegram setup ==="
echo
echo "1. In Telegram, message @BotFather, run /newbot (or reuse an existing bot you own),"
echo "   and copy the bot token it gives you."
echo
echo -n "Paste the bot token: "
read -r TELEGRAM_BOT_TOKEN

if [[ -z "$TELEGRAM_BOT_TOKEN" ]]; then
  echo "No token given, aborting."
  exit 1
fi

echo
echo "2. Now in Telegram:"
echo "   - Create a new group (just the operator for now — see README on who sees briefs)."
echo "   - Add your bot to the group."
echo "   - Send any message in the group (e.g. \"hi\")."
echo
echo -n "Press enter once you've sent a message in the group... "
read -r _

echo
echo "Looking up the group chat_id via getUpdates..."

UPDATES="$(curl -s "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/getUpdates")"

TELEGRAM_CHAT_ID="$(echo "$UPDATES" | grep -o '"chat":{"id":-\{0,1\}[0-9]*' | tail -1 | grep -o -- '-\{0,1\}[0-9]*$')"

if [[ -z "$TELEGRAM_CHAT_ID" ]]; then
  echo "Couldn't find a chat_id in the getUpdates response:"
  echo "$UPDATES"
  echo
  echo "Make sure you sent a message in the group AFTER adding the bot, then re-run this script."
  exit 1
fi

echo "Found chat_id: $TELEGRAM_CHAT_ID"

mkdir -p "$CONFIG_DIR"
cat > "$SECRETS" <<EOF
TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN}"
TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID}"
EOF
chmod 600 "$SECRETS"

echo "Wrote $SECRETS (chmod 600)."
echo
echo "Sending a test message..."

RESPONSE_FILE="$(mktemp -t ai-ea-telegram-setup)"
curl -s -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
  --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
  --data-urlencode "text=EA assistant connected ✓" \
  -o "$RESPONSE_FILE"

if grep -q '"ok":true' "$RESPONSE_FILE"; then
  echo "Test message sent — check the group."
  rm -f "$RESPONSE_FILE"
else
  echo "Test message failed, response:"
  cat "$RESPONSE_FILE"
  rm -f "$RESPONSE_FILE"
  exit 1
fi

echo
echo "Setup complete. ensure.sh will now push briefs to this group once the completeness gate passes."
