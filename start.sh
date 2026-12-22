#!/usr/bin/env bash
set -euo pipefail
: "${WEB_PASSWORD:?}" "${BACKUP_KEY:?}" "${DATABASE_URL:?}" "${OPENROUTER_API_KEY:?}" "${WHATSAPP_ALLOWED_USERS:?}"
H="$HOME/.hermes"
mkdir -p "$H" "$HOME/repo"
cp /app/SOUL.md "$H/SOUL.md"
env | grep -E '^(WHATSAPP_|OPENROUTER_API_KEY=)' > "$H/.env"
echo 'WHATSAPP_MENTION_PATTERNS=["(?i)\\blegend\\b"]' >> "$H/.env"
printf '%s\n' WHATSAPP_ENABLED=true WHATSAPP_MODE=bot WHATSAPP_GROUP_POLICY=open WHATSAPP_REQUIRE_MENTION=true >> "$H/.env"
chmod 600 "$H/.env"

hermes config set model.provider openrouter
hermes config set model.default "${MODEL:-deepseek/deepseek-chat}"
hermes config set terminal.cwd "$HOME/repo"
hermes config set whatsapp.unauthorized_dm_behavior ignore

if [ -n "${GITHUB_TOKEN:-}" ] && [ -n "${BOT_REPO:-}" ]; then
  git config --global credential.helper store
  git config --global user.name "Legend Agent"
  git config --global user.email "legend@users.noreply.github.com"
  printf 'https://x-access-token:%s@github.com\n' "$GITHUB_TOKEN" > "$HOME/.git-credentials"
  chmod 600 "$HOME/.git-credentials"
  printf '%s' "$GITHUB_TOKEN" | env -u GITHUB_TOKEN -u GH_TOKEN gh auth login --with-token || echo "gh login failed"
  git clone "https://github.com/$BOT_REPO.git" "$HOME/repo" || echo "clone failed"
fi

python3 /app/sync.py restore || echo "restore failed"
python3 /app/sync.py watch &
trap 'python3 /app/sync.py save; exit 0' TERM INT

# Password-protected pairing page
ttyd -p "${PORT:-10000}" -W -c "legend:$WEB_PASSWORD" hermes whatsapp &

(
  while true; do
    if [ -f "$H/platforms/whatsapp/session/creds.json" ] && ! pgrep -f -- --pair-only >/dev/null; then
      hermes gateway || true
    fi
    sleep 10
  done
) &
wait
