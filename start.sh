#!/usr/bin/env bash
set -euo pipefail
: "${OPENROUTER_API_KEY:?}" "${BACKUP_KEY:?}" "${DATABASE_URL:?}" "${WHATSAPP_ALLOWED_USERS:?}"
H="$HOME/.hermes"
mkdir -p "$H" "$HOME/repo"
mkdir -p "$H/whatsapp/session" "$H/platforms/whatsapp"
ln -sfn "$H/whatsapp/session" "$H/platforms/whatsapp/session"
cp /app/SOUL.md "$H/SOUL.md"
{
  echo "WHATSAPP_ENABLED=true"
  echo "WHATSAPP_MODE=bot"
  echo "WHATSAPP_ALLOWED_USERS=$WHATSAPP_ALLOWED_USERS"
  echo "WHATSAPP_GROUP_POLICY=pairing"
  echo "WHATSAPP_REQUIRE_MENTION=true"
  echo 'WHATSAPP_MENTION_PATTERNS=["(?i)\\blegend\\b"]'
  echo "OPENROUTER_API_KEY=$OPENROUTER_API_KEY"
} > "$H/.env"
chmod 600 "$H/.env"

hermes config set model.provider openrouter
hermes config set model.default "${MODEL:-deepseek/deepseek-chat}"
hermes config set terminal.cwd "$HOME/repo"
hermes config set whatsapp.unauthorized_dm_behavior ignore

if [ -n "${GITHUB_TOKEN:-}" ] && [ -n "${BOT_REPO:-}" ]; then
  git config --global user.name "Legend Agent"
  git config --global user.email "legend@users.noreply.github.com"
  git clone "https://x-access-token:${GITHUB_TOKEN}@github.com/${BOT_REPO}.git" "$HOME/repo" 2>/dev/null || echo "clone failed"
fi

python3 /app/sync.py restore || echo "restore failed"
python3 /app/sync.py watch &
trap 'python3 /app/sync.py save; exit 0' TERM INT

if [ "${PAIR_MODE:-0}" = "1" ]; then
  # Pairing only: password-protected QR page. Set PAIR_MODE back to 0 after pairing.
  ttyd -p "${PORT:-10000}" -W -c "legend:${WEB_PASSWORD:?}" hermes whatsapp
else
  # Health server so Render sees an open port and UptimeRobot can ping it
  python3 -m http.server "${PORT:-10000}" >/dev/null 2>&1 &
  while true; do
    hermes gateway || true
    sleep 10
  done
fi