#!/usr/bin/env bash
set -euo pipefail
: "${OPENROUTER_API_KEY:?}" "${BACKUP_KEY:?}" "${DATABASE_URL:?}" "${WHATSAPP_ALLOWED_USERS:?}"
H="$HOME/.hermes"
mkdir -p "$H" "$HOME/repo"
cp /app/SOUL.md "$H/SOUL.md"
{
  echo "WHATSAPP_ENABLED=true"
  echo "WHATSAPP_MODE=bot"
  echo "WHATSAPP_ALLOWED_USERS=$WHATSAPP_ALLOWED_USERS"
  echo "WHATSAPP_GROUP_POLICY=open"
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
  # Pairing only: open the password-protected page, scan the QR, then set PAIR_MODE to 0
  ttyd -p "${PORT:-10000}" -W -c "legend:${WEB_PASSWORD:?}" hermes whatsapp
else
  while true; do
    hermes gateway || true
    sleep 10
  done
fi