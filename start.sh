#!/usr/bin/env bash
set -euo pipefail
: "${WEB_PASSWORD:?}" "${BACKUP_KEY:?}" "${DATABASE_URL:?}" "${OPENROUTER_API_KEY:?}" "${WHATSAPP_ALLOWED_USERS:?}"
H="$HOME/.hermes"
mkdir -p "$H/whatsapp/session" "$HOME/repo"
cp /app/SOUL.md "$H/SOUL.md"
env | grep -E '^(WHATSAPP_|OPENROUTER_API_KEY=)' > "$H/.env"
echo 'WHATSAPP_MENTION_PATTERNS=["(?i)\\blegend\\b"]' >> "$H/.env"
printf '%s\n' WHATSAPP_ENABLED=true WHATSAPP_MODE=bot WHATSAPP_GROUP_POLICY=allowlist WHATSAPP_REQUIRE_MENTION=true >> "$H/.env"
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

# Pairing with phone number + code (no QR)
cat > /app/pair.sh <<'PAIR_SH'
#!/usr/bin/env bash
if grep -qs '"account"' "$HOME/.hermes/whatsapp/session/creds.json"; then
  echo "WhatsApp is already linked. You can close this page."; sleep 3600; exit 0
fi
# Reopened page: show the running code instead of starting a second pairing
if [ -f /tmp/pair.pid ] && kill -0 "$(cat /tmp/pair.pid)" 2>/dev/null; then
  exec tail -n +1 -f /tmp/pair.log
fi
# Hermes keeps its own Node outside PATH
NODE="$HOME/.hermes/node/bin/node"
[ -x "$NODE" ] || NODE=$(find / -name node -path '*/bin/node' -not -path '/proc/*' -not -path '*/node_modules/*' 2>/dev/null | head -n1)
[ -x "$NODE" ] || { echo "Node not found"; sleep 3600; exit 1; }
export PATH="$(dirname "$NODE"):$PATH"
D=$(dirname "$(find / -type f -path '*whatsapp-bridge/bridge.js' -not -path '*/node_modules/*' 2>/dev/null | head -n1)")
cd "$D" || exit 1
[ -d node_modules/@whiskeysockets/baileys ] || { echo "Installing, wait a few minutes..."; npm install; }
cat > legend-pair.mjs <<'JS'
import makeWASocket, { useMultiFileAuthState, fetchLatestBaileysVersion, Browsers, DisconnectReason } from '@whiskeysockets/baileys';
import pino from 'pino';
import fs from 'fs';
import readline from 'readline';

const dir = process.env.HOME + '/.hermes/whatsapp/session';
// Keep pairing alive when the phone leaves the browser
let entered = false;
process.on('SIGHUP', () => { if (!entered) process.exit(0); });
process.stdout.on('error', () => {});
fs.writeFileSync('/tmp/pair.log', '');
const print = console.log;
console.log = (...a) => { fs.appendFileSync('/tmp/pair.log', a.join(' ') + '\n'); print(...a); };
const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
const answer = await new Promise(r => rl.question('Bot WhatsApp number (e.g. 2348012345678): ', r));
rl.close();
let number = answer.replace(/\D/g, '');
if (number.startsWith('0')) number = '234' + number.slice(1);
entered = true;
fs.writeFileSync('/tmp/pair.pid', String(process.pid));
setTimeout(() => { console.log('Timed out. Refresh the page to try again.'); process.exit(1); }, 600000);

let tries = 0;
async function start() {
  const { state, saveCreds } = await useMultiFileAuthState(dir);
  const { version } = await fetchLatestBaileysVersion();
  const sock = makeWASocket({ auth: state, version, browser: Browsers.ubuntu('Chrome'), logger: pino({ level: 'silent' }) });
  sock.ev.on('creds.update', saveCreds);
  let asked = false;
  sock.ev.on('connection.update', async ({ connection, lastDisconnect, qr }) => {
    if (qr && !asked && !state.creds.account) {
      asked = true;
      try {
        const code = await sock.requestPairingCode(number);
        console.log('\n  YOUR CODE: ' + code.slice(0, 4) + '-' + code.slice(4));
        console.log('\n  WhatsApp > Linked devices > Link a device > Link with phone number instead\n');
      } catch (e) { console.log('Could not get code:', e.message); }
    }
    if (connection === 'open') {
      console.log('CONNECTED! Wait 20 seconds...');
      setTimeout(() => { console.log('Done. You can close this page.'); process.exit(0); }, 20000);
    }
    if (connection === 'close') {
      const status = lastDisconnect?.error?.output?.statusCode;
      if (status === DisconnectReason.restartRequired) return start();
      if (!state.creds.account) fs.rmSync(dir, { recursive: true, force: true });
      if (++tries < 3) return start();
      console.log('Pairing failed (status ' + status + '). Refresh the page to try again.');
      process.exit(1);
    }
  });
}
fs.mkdirSync(dir, { recursive: true });
if (!fs.existsSync(dir + '/creds.json') || !fs.readFileSync(dir + '/creds.json', 'utf8').includes('"account"'))
  fs.rmSync(dir, { recursive: true, force: true });
start();
JS
exec node legend-pair.mjs
PAIR_SH

# Password-protected pairing page
ttyd -p "${PORT:-10000}" -W -c "legend:$WEB_PASSWORD" bash /app/pair.sh &

(
  while true; do
    if grep -qs '"account"' "$H/whatsapp/session/creds.json" && ! pgrep -f legend-pair.mjs >/dev/null; then
      hermes gateway || true
    fi
    sleep 10
  done
) &
wait
