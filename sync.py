"""Encrypted backup of the WhatsApp login to Postgres. Usage: restore | save | watch"""
import base64, hashlib, io, os, pathlib, sys, tarfile, time
import psycopg
from cryptography.fernet import Fernet

DIR = pathlib.Path.home() / ".hermes/whatsapp/session"
KEY = Fernet(base64.urlsafe_b64encode(hashlib.sha256(os.environ["BACKUP_KEY"].encode()).digest()))

def db():
    c = psycopg.connect(os.environ["DATABASE_URL"], autocommit=True)
    c.execute("CREATE TABLE IF NOT EXISTS wa_session (id int PRIMARY KEY, data bytea)")
    return c

def files():
    return sorted(p for p in DIR.rglob("*") if p.is_file() and p.suffix not in (".log", ".pid"))

def digest():
    h = hashlib.sha256()
    for p in files():
        try:
            h.update(p.name.encode() + p.read_bytes())
        except FileNotFoundError:  # the bridge deleted it while we were reading
            pass
    return h.digest()

def save():
    creds = DIR / "creds.json"
    if not creds.exists() or b'"account"' not in creds.read_bytes():
        return
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as t:
        for p in files():
            try:
                t.add(p, arcname=str(p.relative_to(DIR)))
            except FileNotFoundError:
                pass
    with db() as c:
        c.execute("INSERT INTO wa_session VALUES (1, %s) ON CONFLICT (id) DO UPDATE SET data = EXCLUDED.data",
                  (KEY.encrypt(buf.getvalue()),))

def restore():
    with db() as c:
        row = c.execute("SELECT data FROM wa_session WHERE id = 1").fetchone()
    if row:
        DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
        with tarfile.open(fileobj=io.BytesIO(KEY.decrypt(bytes(row[0]))), mode="r:gz") as t:
            t.extractall(DIR, filter="data")

def watch():
    last = None
    while True:
        try:
            now = digest()
            if now != last:
                save()
                last = now
        except Exception as e:
            print("backup failed:", type(e).__name__, flush=True)
        time.sleep(60)

{"restore": restore, "save": save, "watch": watch}[sys.argv[1]]()
