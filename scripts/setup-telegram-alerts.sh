#!/bin/zsh
# Connects the sale alerts (ALERT_WEBHOOK_URL) to a Telegram channel: asks for the bot token (hidden), finds the
# channel the bot administers, sends a test message in the Worker's own format, then stores the secret.
# Before running: make the bot an administrator of the channel and post any message in it.
set -eu
cd "$(dirname "$0")/../backend"

read -s "TOKEN?Jeton du bot Telegram : "; echo
API="https://api.telegram.org/bot$TOKEN"

CHAT_ID=$(curl -fsS --max-time 20 "$API/getUpdates" | grep -o '"chat":{"id":-100[0-9]*' | tail -1 | grep -o -e '-100[0-9]*' || true)
if [ -z "$CHAT_ID" ]; then
  echo "Canal introuvable : vérifiez le jeton, que le bot est administrateur du canal, puis écrivez un message dans le canal et relancez." >&2
  exit 1
fi

URL="$API/sendMessage?chat_id=$CHAT_ID"
curl -fsS --max-time 20 -o /dev/null -H 'Content-Type: application/json' \
  -d '{"text":"Plaid : alertes de vente branchées","content":"Plaid : alertes de vente branchées"}' "$URL"
echo "Message de test envoyé dans le canal $CHAT_ID."

printf '%s' "$URL" | npx wrangler secret put ALERT_WEBHOOK_URL
