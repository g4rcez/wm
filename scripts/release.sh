#!/usr/bin/env bash
# Releases wm from this Mac: tests, bumps Version.swift, builds a universal wm.app signed with a Developer ID certificate,
# has Apple notarize it, then commits, tags, pushes, creates the GitHub release with the app attached and writes
# Formula/wm.rb of the Homebrew tap (g4rcez/homebrew-tap) from scripts/wm.rb.in. It uses your own keychain, `gh` login and
# git access: CI holds no secret.
#
#   scripts/release.sh patch|minor|major|X.Y.Z [--dry-run]
#
# It needs, once on this Mac (see "Releases and signing" in the development docs):
#   - a "Developer ID Application" certificate in the keychain, of the team that scripts/signing-team-id names;
#   - notarytool credentials in the keychain profile `wm-notary` (NOTARY_PROFILE picks another).
# It waits up to 2 hours for Apple (NOTARY_TIMEOUT, such as 30m or 4h, picks another limit).
set -euo pipefail

cd "$(dirname "$0")/.."

usage() { echo "usage: scripts/release.sh patch|minor|major|X.Y.Z [--dry-run]" >&2; exit 2; }
die() { echo "error: $*" >&2; exit 1; }

bump="${1:-}"; [ -n "$bump" ] || usage
dry=0; [ "${2:-}" = "--dry-run" ] && dry=1
file=Sources/Common/Version.swift

[ "$(git branch --show-current)" = "main" ] || die "release from main"
[ -z "$(git status --porcelain)" ] || die "the working tree is not clean"
git fetch --quiet origin main --tags
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main is not in sync with origin/main"

# The same team for every release, or macOS asks every user for the permissions again. A renewed certificate of the same team
# keeps them, so the pin is the team and not one certificate.
team="$(tr -d '[:space:]' < scripts/signing-team-id 2>/dev/null || true)"
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || die "no team pinned: write your Team ID to scripts/signing-team-id and commit it"
identity="$(scripts/signing-identity.sh --release)"
[ -n "$identity" ] \
    || die "no \"Developer ID Application\" certificate of team $team in your keychain (see the development docs)"
notary_profile="${NOTARY_PROFILE:-wm-notary}"
xcrun notarytool history --keychain-profile "$notary_profile" >/dev/null 2>&1 \
    || die "notarytool cannot use the keychain profile $notary_profile: run xcrun notarytool store-credentials $notary_profile"
gh auth status >/dev/null 2>&1 || die "gh is not logged in: run gh auth login"

current="$(sed -n 's/.*wmVersion = "\(.*\)".*/\1/p' "$file")"
[ -n "$current" ] || die "no wmVersion in $file"
IFS=. read -r major minor patch <<<"$current"

case "$bump" in
  patch) next="$major.$minor.$((patch + 1))" ;;
  minor) next="$major.$((minor + 1)).0" ;;
  major) next="$((major + 1)).0.0" ;;
  *) [[ "$bump" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage; next="$bump" ;;
esac
tag="v$next"

git rev-parse -q --verify "refs/tags/$tag" >/dev/null && die "tag $tag already exists"
[ "$(printf '%s\n%s\n' "$current" "$next" | sort -V | tail -1)" = "$next" ] && [ "$current" != "$next" ] \
  || die "$next is not newer than $current"

# Users read what changed in the release notes: a release says what it changes for them.
scripts/changelog.sh check CHANGELOG.md || die "write the changes of $next under ## Unreleased in CHANGELOG.md first"

echo "release: $current -> $next ($tag)"
[ "$dry" = 1 ] && { echo "dry run: nothing changed"; exit 0; }

# Tests that hang must not hold the terminal.
timeout_cmd="$(command -v timeout || command -v gtimeout || true)"
${timeout_cmd:+$timeout_cmd 600} swift test

# The release commit is made before the build, so that `wm version` of the app names the commit that the tag points to. Until the
# push, a failure takes the commit and the tag back; the working tree was clean at the start, so nothing of yours is lost.
work="$(mktemp -d)"
base="$(git rev-parse HEAD)"
published=0
cleanup() {
    if [ "$published" != 1 ]; then
        git tag -d "$tag" >/dev/null 2>&1 || true
        git reset --quiet --hard "$base"
    fi
    rm -rf "$work"
}
trap cleanup EXIT

scripts/changelog.sh notes CHANGELOG.md > "$work/notes.md"
sed -i '' "s/wmVersion = \"$current\"/wmVersion = \"$next\"/" "$file"
scripts/changelog.sh stamp CHANGELOG.md "$next"
git add "$file" CHANGELOG.md
git commit -q -m "chore(release): $tag" -m "- Bump the version so \`wm version\` matches the tag and the app of the release."
commit="$(git rev-parse --short=12 HEAD)"
want="wm $next (commit $commit)"

# A universal binary: the package supports Intel Macs too.
WM_COMMIT="$commit" CODESIGN_IDENTITY="$identity" TIMESTAMP=1 STRIP=1 NO_START=1 NO_STOP=1 SWIFT_BUILD_FLAGS="--arch arm64 --arch x86_64" \
    ./build-app.sh release

app=.build/wm.app
codesign -dr - "$app" 2>&1 | grep 'designated =>'
codesign --verify --deep --strict "$app"
for arch in arm64 x86_64; do
    lipo "$app/Contents/MacOS/wmd" -verify_arch "$arch" || die "the app has no $arch slice"
done
[ "$("$app/Contents/MacOS/wm" --version)" = "$want" ] || die "the built app does not say \"$want\""

# The asset is public: no folder of this machine goes in it.
if LC_ALL=C grep -qaF "$HOME/" "$app/Contents/MacOS/"*; then die "the binaries name folders under your home"; fi

# Apple checks the app and issues a ticket; stapling puts it in the bundle, so Gatekeeper accepts the app without the network.
ditto -c -k --keepParent "$app" "$work/notarize.zip"
# Usually a few minutes, but Apple can take much longer, above all for the first submissions of an account.
notary_timeout="${NOTARY_TIMEOUT:-2h}"
echo "notarizing (usually a few minutes; waiting up to $notary_timeout)..."
xcrun notarytool submit "$work/notarize.zip" --keychain-profile "$notary_profile" --wait --timeout "$notary_timeout" \
    --output-format json > "$work/notary.json" || true
status="$(plutil -extract status raw -o - "$work/notary.json" 2>/dev/null || true)"
if [ "$status" != "Accepted" ]; then
    cat "$work/notary.json" >&2
    submission="$(plutil -extract id raw -o - "$work/notary.json" 2>/dev/null || true)"
    # No verdict is not a rejection: the wait ran out, or the connection failed.
    case "$status" in
        "" | "In Progress")
            die "no answer from Apple (waited up to $notary_timeout), nothing was published. Ask later with:
  xcrun notarytool info ${submission:-<id>} --keychain-profile $notary_profile
then run the release again" ;;
    esac
    [ -z "$submission" ] || xcrun notarytool log "$submission" --keychain-profile "$notary_profile" >&2 || true
    die "Apple did not accept the app (status: $status)"
fi
xcrun stapler staple "$app"

asset="wm-$next-macos.tar.gz"
mkdir "$work/pack"
ditto "$app" "$work/pack/wm.app"
cp LICENSE "$work/pack/"
# The owners, extended attributes and Mac metadata of the files would put your user name and local data in the public archive.
COPYFILE_DISABLE=1 tar --uid 0 --gid 0 --uname root --gname wheel --no-xattrs --no-mac-metadata \
    -C "$work/pack" -czf "$work/$asset" wm.app LICENSE
# Nothing is committed or published unless the archive passes: notarized, the same requirement, nothing personal.
scripts/verify-release.sh "$work/$asset" "$want"
sha="$(shasum -a 256 "$work/$asset" | cut -d' ' -f1)"
echo "$sha" > "$work/$asset.sha256"

git tag -a "$tag" -m "wm $next"
[ "$(git rev-parse --short=12 "$tag^{commit}")" = "$commit" ] || die "the tag $tag is not on the commit $commit that the app names"
# From the push on, nothing is taken back.
published=1
git push origin main "$tag"

gh release create "$tag" "$work/$asset" "$work/$asset.sha256" --title "wm $next" --notes-file "$work/notes.md" --generate-notes --verify-tag

# brew downloads from the release: the tap moves only when it serves the file that passed the checks.
gh release download "$tag" -p "$asset" -D "$work/published"
[ "$(shasum -a 256 "$work/published/$asset" | cut -d' ' -f1)" = "$sha" ] \
    || die "the published $asset is not the verified one: the tap was not changed"

url="https://github.com/g4rcez/wm/releases/download/$tag/$asset"
git clone --quiet git@github.com:g4rcez/homebrew-tap.git "$work/tap"
sed -e "s#@URL@#$url#" -e "s#@SHA256@#$sha#" -e "s#@TEAM@#$team#" scripts/wm.rb.in > "$work/tap/Formula/wm.rb"
git -C "$work/tap" add Formula/wm.rb
git -C "$work/tap" commit --quiet -m "wm $next"
git -C "$work/tap" push --quiet origin HEAD:main
# The tap must serve exactly this release: read the formula back from GitHub, not from the clone that wrote it.
git -C "$work/tap" fetch --quiet origin main
served="$(git -C "$work/tap" show origin/main:Formula/wm.rb)"
grep -qxF "  url \"$url\"" <<<"$served" && grep -qxF "  sha256 \"$sha\"" <<<"$served" \
    || die "the tap does not serve $tag: its Formula/wm.rb has another url or checksum"
echo "tap: Formula/wm.rb serves exactly $tag ($want); run: brew update && brew upgrade g4rcez/tap/wm"
