"""Adds phone-number pairing (PAIR_PHONE) and a group list file to the Hermes WhatsApp bridge. Usage: patch_pairing.py bridge.js"""
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
source = path.read_text(encoding="utf-8")


def replace_once(old, new):
    global source
    count = source.count(old)
    if count != 1:
        sys.exit(f"patch failed: expected 1 match for {old!r}, found {count}")
    source = source.replace(old, new)


# WhatsApp can reject code linking when the browser name is not a standard one.
replace_once(
    "browser: ['Hermes Agent', 'Chrome', '120.0'],",
    "browser: process.env.PAIR_PHONE ? ['Ubuntu', 'Chrome', '22.04.4'] : ['Hermes Agent', 'Chrome', '120.0'],",
)

replace_once(
    "    if (qr) {\n",
    """    if (qr && PAIR_ONLY && process.env.PAIR_PHONE) {
      if (!sock.pairingAsked) {
        sock.pairingAsked = true;
        sock.requestPairingCode(process.env.PAIR_PHONE.replace(/\\D/g, ''))
          .then((code) => console.log(`PAIRING CODE: ${code}`))
          .catch((err) => { console.log(`Pairing code failed: ${err.message}`); process.exit(1); });
      }
    } else if (qr) {
""",
)

# Every 30 seconds, save the groups (id and name) for groups.py to read.
source += """
import { writeFileSync as writeGroupsFile } from 'node:fs';
setInterval(async () => {
  try {
    const all = await sock.groupFetchAllParticipating();
    const list = Object.values(all).map((g) => ({ id: g.id, name: g.subject }));
    writeGroupsFile('/root/.hermes/groups.json', JSON.stringify(list));
  } catch {}
}, 30000).unref();
"""

path.write_text(source, encoding="utf-8")
print("pairing patch applied")
