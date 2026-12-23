"""Choose which WhatsApp groups the bot replies in. Usage: list | accept 1,3 | accept none | apply"""
import json, os, pathlib, re, sys

H = pathlib.Path(os.environ.get("HERMES_DIR", "/root/.hermes"))
FOUND = H / "groups.json"                          # written by the bridge
SHOWN = H / "groups_shown.json"                    # keeps the numbers stable between list and accept
ALLOWED = H / "whatsapp/session/allowed-groups.txt"  # inside the session folder, so sync.py backs it up


def allowed():
    return ALLOWED.read_text().split() if ALLOWED.exists() else []


def apply():
    ids = allowed() + os.environ.get("WHATSAPP_GROUP_ALLOWED_USERS", "").split(",")
    value = ",".join(dict.fromkeys(i.strip() for i in ids if i.strip()))
    env = H / ".env"
    lines = [l for l in env.read_text().splitlines() if not l.startswith("WHATSAPP_GROUP_ALLOWED_USERS=")]
    env.write_text("\n".join(lines + ["WHATSAPP_GROUP_ALLOWED_USERS=" + value]) + "\n")


def show():
    if not FOUND.exists():
        sys.exit("Group list never ready. Wait 1 minute, try again.")
    groups = sorted(json.loads(FOUND.read_text()), key=lambda g: (g.get("name") or "").lower())
    SHOWN.write_text(json.dumps(groups))
    on = set(allowed())
    for n, g in enumerate(groups, 1):
        print(f"{n}. {g.get('name') or g['id']}{'  [ON]' if g['id'] in on else ''}")
    print("Reply: legend accept 1,3  (this replaces the old choice)")


def accept(choice):
    if not SHOWN.exists():
        sys.exit("Run list first.")
    groups = json.loads(SHOWN.read_text())
    nums = [] if choice.strip().lower() == "none" else [int(x) for x in re.findall(r"\d+", choice)]
    if (not nums and choice.strip().lower() != "none") or any(n < 1 or n > len(groups) for n in nums):
        sys.exit("Wrong number. Run list again.")
    ALLOWED.write_text("\n".join(groups[n - 1]["id"] for n in nums))
    apply()
    (H / "restart").touch()
    print("Saved:", ", ".join(groups[n - 1].get("name") or "?" for n in nums) or "no group")
    print("Bot go restart in about 15 seconds.")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "list"
    if cmd == "accept":
        accept(" ".join(sys.argv[2:]))
    else:
        {"list": show, "apply": apply}[cmd]()
