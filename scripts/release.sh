#!/bin/sh
# Release Glide: one command from a committed change to an update the app can install.
#
#   scripts/release.sh            next patch version (0.4.0 -> 0.4.1)
#   scripts/release.sh minor      next minor version (0.4.1 -> 0.5.0)
#   scripts/release.sh 1.2.3      that exact version
#   make release [BUMP=minor]     the same
#
# Steps: check the tree is clean and on main, set the version everywhere, run
# the key tests, build dist/Glide.dmg on this Mac (ad-hoc signed, not
# notarized), write and sign the update manifest with the key in the login
# Keychain, commit, tag, push to the private repo and publish the GitHub
# release as the repo's owner account (gh CLI). The installed Glide then finds
# it under Check for Updates.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
PY="$ROOT/.venv/bin/python"
REPO="$("$PY" -c 'from freefall.update import FEED_REPO; print(FEED_REPO)')"
OWNER="${REPO%%/*}"

step() { printf '\n==> %s\n' "$1"; }
fail() { printf '\nerror: %s\n' "$1" >&2; exit 1; }

step "Checks"
[ -z "$(git status --porcelain)" ] || fail "commit or stash your changes first (git status)"
[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || fail "release from the main branch"
GH_TOKEN="$(gh auth token --hostname github.com --user "$OWNER" 2>/dev/null)" || fail "sign in to GitHub as $OWNER: gh auth login"
export GH_TOKEN
security find-generic-password -s glide-update-signing -a glide >/dev/null 2>&1 \
  || fail "the update signing key is missing from the login Keychain (glide-update-signing)"

CURRENT="$("$PY" -c 'import freefall; print(freefall.__version__)')"
BUMP="${1:-patch}"
VERSION="$("$PY" - "$CURRENT" "$BUMP" <<'EOF'
import re, sys
cur, bump = sys.argv[1], sys.argv[2]
ma, mi, pa = map(int, cur.split("."))
if re.fullmatch(r"\d+\.\d+\.\d+", bump):
    new = tuple(map(int, bump.split(".")))
    if new <= (ma, mi, pa):
        sys.exit(f"error: {bump} is not newer than {cur}")
    print(bump)
elif bump == "patch":
    print(f"{ma}.{mi}.{pa + 1}")
elif bump == "minor":
    print(f"{ma}.{mi + 1}.0")
elif bump == "major":
    print(f"{ma + 1}.0.0")
else:
    sys.exit(f"error: unknown bump {bump!r} (patch, minor, major or X.Y.Z)")
EOF
)"
TAG="v$VERSION"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && fail "tag $TAG already exists"
echo "    $CURRENT -> $VERSION"

step "Version $VERSION everywhere"
"$PY" - "$VERSION" <<'EOF'
import re, sys
from pathlib import Path
v = sys.argv[1]
mm = ".".join(v.split(".")[:2])
def sub(path, pattern, repl, count=1):
    p = Path(path); s = p.read_text()
    new, n = re.subn(pattern, repl, s, count=count, flags=re.M)
    if n != count:
        sys.exit(f"error: version not found in {path}")
    p.write_text(new)
sub("pyproject.toml", r'^version = "[^"]+"', f'version = "{v}"')
sub("src/freefall/__init__.py", r'^__version__ = "[^"]+"', f'__version__ = "{v}"')
sub("app/Sources/FreefallCore/Protocol.swift", r'public static let version = "[^"]+"', f'public static let version = "{v}"')
sub("app/Sources/FreefallCore/Protocol.swift", r'public static let clientName = "Glide\.app/[^"]+"', f'public static let clientName = "Glide.app/{mm}"')
plist = Path("app/Resources/Glide-Info.plist"); s = plist.read_text()
s = re.sub(r"(<key>CFBundleShortVersionString</key>\s*<string>)[^<]+", rf"\g<1>{v}", s)
build = int(re.search(r"<key>CFBundleVersion</key>\s*<string>(\d+)", s).group(1)) + 1
s = re.sub(r"(<key>CFBundleVersion</key>\s*<string>)\d+", rf"\g<1>{build}", s)
plist.write_text(s)
EOF

step "Key tests"
"$PY" -m pytest -q -p no:cacheprovider tests/test_update.py tests/test_update_private.py \
  tests/test_claude_plan_provider.py tests/test_handsfree.py

step "Build dist/Glide.dmg"
scripts/build_dmg.sh

step "Sign the update manifest"
REL="$ROOT/dist/release-$VERSION"
rm -rf "$REL"
"$PY" scripts/release_manifest.py "$VERSION" "$ROOT/dist/Glide.dmg" "$REL"

step "Commit, tag and push"
git add pyproject.toml src/freefall/__init__.py app/Sources/FreefallCore/Protocol.swift app/Resources/Glide-Info.plist
git commit -q -m "Glide $VERSION"
git tag -a "$TAG" -m "Glide $VERSION"
git -c credential.helper= -c credential.helper='!gh auth git-credential' push -q origin main "$TAG"

step "Publish the release"
gh release create "$TAG" --repo "$REPO" --title "Glide $VERSION" --notes "Glide $VERSION" \
  "$ROOT/dist/Glide.dmg" "$REL/glide-update.json" "$REL/glide-update.json.sig"
echo "    https://github.com/$REPO/releases/tag/$TAG"
echo "    Installed Glide: Settings > General > Check for Updates finds it."
