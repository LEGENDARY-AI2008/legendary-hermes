FROM ubuntu:24.04
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl git gh ttyd procps xz-utils ripgrep python3 python3-psycopg python3-cryptography
RUN curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash -s -- --skip-setup --skip-browser
ENV PATH="/root/.local/bin:/usr/local/bin:/usr/bin:/bin"
WORKDIR /app
COPY start.sh sync.py SOUL.md ./
CMD ["bash", "/app/start.sh"]
