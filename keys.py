import pathlib, sys

H = pathlib.Path("/root/.hermes")
keys = [k.strip() for k in (H / "keys.txt").read_text().split(",") if k.strip()]
pos = H / "key_index"
i = int(pos.read_text()) if pos.exists() else 0
cmd = sys.argv[1]
if cmd == "next":
    i += 1
i %= len(keys)

if cmd != "status":
    pos.write_text(str(i))
    env = H / ".env"
    lines = [l for l in env.read_text().splitlines()
             if not l.startswith("OPENROUTER_API_KEY=")]
    env.write_text("\n".join(lines + ["OPENROUTER_API_KEY=" + keys[i]]) + "\n")
if cmd == "next":
    (H / "restart").touch()

print(f"Using key {i + 1} of {len(keys)}")