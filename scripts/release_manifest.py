"""Write and sign Glide's update manifest for one release.

    python scripts/release_manifest.py VERSION DMG OUTDIR

Writes OUTDIR/glide-update.json and OUTDIR/glide-update.json.sig. The Ed25519
private key is read from the login Keychain (service glide-update-signing,
account glide) through `security`, kept in memory only and never printed.
The signature is checked against the public key shipped in
src/freefall/update_keys.json before anything is written, so a release can
never carry a manifest this build's updater would refuse.
"""

from __future__ import annotations

import base64
import datetime as dt
import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

from freefall import update  # noqa: E402

REPO = update.FEED_REPO


def private_key() -> bytes:
    r = subprocess.run(
        ["security", "find-generic-password", "-s", "glide-update-signing", "-a", "glide", "-w"],
        capture_output=True,
        text=True,
    )
    if r.returncode != 0:
        sys.exit("error: the Glide update signing key is not in the login Keychain (glide-update-signing)")
    key = base64.b64decode(r.stdout.strip(), validate=True)
    if len(key) != 32:
        sys.exit("error: the Glide update signing key in the Keychain is not an Ed25519 key")
    return key


def main(version: str, dmg: str, outdir: str) -> None:
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

    if not update.SEMVER.fullmatch(version):
        sys.exit(f"error: {version!r} is not X.Y.Z")
    data = Path(dmg).read_bytes()
    tag = f"v{version}"
    manifest = {
        "schema": 1,
        "version": version,
        "tag": tag,
        "published": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "notes_url": f"https://github.com/{REPO}/releases/tag/{tag}",
        "assets": {
            "macos-arm64": {
                "name": Path(dmg).name,
                "sha256": hashlib.sha256(data).hexdigest(),
                "size": len(data),
                "team_id": None,  # ad-hoc signed: the signed manifest and SHA-256 are the proof
            }
        },
    }
    raw = (json.dumps(manifest, indent=2) + "\n").encode()
    sig = base64.b64encode(Ed25519PrivateKey.from_private_bytes(private_key()).sign(raw))
    update.verify_signature(raw, sig, update.load_keys())  # the shipped public key must accept it
    m = update.parse_manifest(raw)
    assert m.tag == tag and m.version == version
    out = Path(outdir)
    out.mkdir(parents=True, exist_ok=True)
    (out / update.MANIFEST_NAME).write_bytes(raw)
    (out / update.SIGNATURE_NAME).write_bytes(sig + b"\n")
    print(f"signed {update.MANIFEST_NAME} for {tag} ({len(data)} bytes, sha256 {manifest['assets']['macos-arm64']['sha256'][:12]}...)")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
