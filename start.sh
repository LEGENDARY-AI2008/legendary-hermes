#!/usr/bin/env bash
set -euo pipefail
: "${OPENROUTER_KEYS:?}" "${BACKUP_KEY:?}" "${DATABASE_URL:?}" "${WHATSAPP_ALLOWED_USERS:?}"
H="$HOME/.hermes"
S="$H/whatsapp/session"
mkdir -p "$H" "$HOME/repo"
mkdir -p "$S" "$H/platforms/whatsapp"
ln -sfn "$S" "$H/platforms/whatsapp/session"
cp /app/SOUL.md "$H/SOUL.md"
cat >> "$H/SOUL.md" <<'SOUL'

## Group commands (only in a direct message, never inside a group)
- "legend groups": run `/usr/bin/python3 /app/groups.py list` and send the output exactly.
- "legend accept <numbers>" or "legend accept none": run `/usr/bin/python3 /app/groups.py accept <numbers>` and send the output exactly.
Never run accept unless the person typed it.
SOUL

# First Gemini key is the fallback. GEMINI_KEYS is optional; empty means no Gemini fallback.
GEMINI_FIRST="${GEMINI_KEYS:-}"
GEMINI_FIRST="${GEMINI_FIRST%%,*}"

{
  echo "WHATSAPP_ENABLED=true"
  echo "WHATSAPP_MODE=bot"
  echo "WHATSAPP_ALLOWED_USERS=$WHATSAPP_ALLOWED_USERS"
  echo "WHATSAPP_GROUP_POLICY=allowlist"
  echo "WHATSAPP_GROUP_ALLOWED_USERS=${WHATSAPP_GROUP_ALLOWED_USERS:-}"
  echo "WHATSAPP_REQUIRE_MENTION=true"
  echo 'WHATSAPP_MENTION_PATTERNS=["(?i)^\\s*legend\\b"]'
  if [ -n "$GEMINI_FIRST" ]; then
    echo "GEMINI_API_KEY=$GEMINI_FIRST"
  fi
} > "$H/.env"
chmod 600 "$H/.env"

# OpenRouter keys: comma separated. keys.py writes the active one into .env.
printf '%s' "$OPENROUTER_KEYS" > "$H/keys.txt"
chmod 600 "$H/keys.txt"
python3 /app/keys.py apply
unset OPENROUTER_KEYS OPENROUTER_API_KEY GEMINI_KEYS
hermes auth reset openrouter || true

hermes config set model.provider openrouter
hermes config set model.default "${MODEL:-openrouter/free}"
hermes config set terminal.cwd "$HOME/repo"
hermes config set whatsapp.unauthorized_dm_behavior ignore
hermes config set quick_commands.nextkey.type exec
hermes config set quick_commands.nextkey.command "/usr/bin/python3 /app/keys.py next"
hermes config set quick_commands.keystatus.type exec
hermes config set quick_commands.keystatus.command "/usr/bin/python3 /app/keys.py status"

# Backup models: the heuristic plugin picks Gemini and OpenRouter fallback models
# and keeps them updated when providers change models.
hermes fallback-heuristic free-providers || true
if [ -n "$GEMINI_FIRST" ]; then
  hermes fallback-heuristic setup openrouter,gemini || true
fi

if [ -n "${GITHUB_TOKEN:-}" ] && [ -n "${BOT_REPO:-}" ]; then
  git config --global user.name "Legend Agent"
  git config --global user.email "legend@users.noreply.github.com"
  git clone "https://x-access-token:${GITHUB_TOKEN}@github.com/${BOT_REPO}.git" "$HOME/repo" 2>/dev/null || echo "clone failed"
fi

# Health server first, so Render sees an open port while pairing. It serves an empty folder.
mkdir -p /tmp/health
python3 -m http.server "${PORT:-10000}" --directory /tmp/health >/dev/null 2>&1 &

# A failed restore stops here (set -e), so a database hiccup never triggers a new pairing.
python3 /app/sync.py restore
# Re-apply the groups chosen earlier (they come back with the session restore).
python3 /app/groups.py apply
GW=""
trap '[ -n "$GW" ] && kill "$GW" 2>/dev/null && wait "$GW" 2>/dev/null; python3 /app/sync.py save; exit 0' TERM INT

if [ "${PAIR_MODE:-0}" = "1" ] || ! grep -q '"account"' "$S/creds.json" 2>/dev/null; then
  : "${PAIR_PHONE:?set PAIR_PHONE to the bot number, country code first, digits only}"
  paired=0
  for attempt in 1 2 3; do
    # A half-finished code pairing leaves creds that cannot log in, so start clean.
    find "$S" -mindepth 1 -delete
    echo "Pairing attempt $attempt of 3. Watch for PAIRING CODE below."
    if timeout 600 bridge-node /opt/wa-bridge/bridge.js --pair-only --session "$S" \
        && grep -q '"account"' "$S/creds.json" 2>/dev/null; then
      paired=1
      break
    fi
    sleep 30
  done
  if [ "$paired" != "1" ]; then
    echo "Pairing failed 3 times. Redeploy to try again."
    sleep infinity
  fi
  python3 /app/sync.py save
fi

python3 /app/sync.py watch &
while true; do
  # Run in the background so the TERM trap can save the session at once.
  hermes gateway &
  GW=$!
  while kill -0 "$GW" 2>/dev/null; do
    # groups.py and keys.py create this file. Wait so the reply goes out first.
    if [ -f "$H/restart" ]; then rm -f "$H/restart"; sleep 15; kill "$GW" 2>/dev/null || true; fi
    sleep 3
  done
  wait "$GW" || true
  sleep 10
done