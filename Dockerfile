FROM ubuntu:24.04
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl git gh ttyd procps xz-utils ripgrep python3 python3-psycopg python3-cryptography
RUN curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash -s -- --skip-setup --skip-browser
ENV PATH="/root/.local/bin:/usr/local/bin:/usr/bin:/bin"
# Install the WhatsApp bridge during build so it does not eat memory at startup
RUN N=/root/.hermes/node/bin/node; [ -x "$N" ] || N=$(find / -name node -path '*/bin/node' -not -path '/proc/*' -not -path '*/node_modules/*' | head -n1); \
    D=$(dirname "$(find / -type f -path '*whatsapp-bridge/bridge.js' -not -path '/proc/*' -not -path '*/node_modules/*' | head -n1)"); \
    cd "$D" && PATH="$(dirname "$N"):$PATH" npm install
WORKDIR /app
COPY start.sh sync.py SOUL.md ./
CMD ["bash", "/app/start.sh"]
