#!/usr/bin/env bash
# Publishes a new version of wm, start to finish. `make publish` runs it. CI signs, notarizes and publishes; this Mac holds no key.
#
#   scripts/publish.sh [patch|minor|major|X.Y.Z] [--dry-run] [--no-install]
#   scripts/publish.sh --check X.Y.Z
#
# It does, in this order, and stops at the first thing that is wrong:
#   1. checks that you are on main, with a clean tree, and that main is not behind origin; commits that origin does not have yet
#      are pushed (scripts/release.sh needs main in sync). When `## Unreleased` in CHANGELOG.md has no entry, it is drafted from
#      the commits since the latest tag (scripts/changelog.sh draft) and committed, so that a release does not stop for that;
#   2. builds (warnings are errors), runs scripts/release.sh as a dry run, then starts the Release workflow and waits for it: tests,
#      release commit, universal signed app, notarization, tag, GitHub release, Homebrew tap (see "Releases and signing" in the
#      development docs). It pulls the release commit at the end;
#   3. checks what was published, with fresh downloads and not with what the release left on this Mac: the tag is on main, the asset
#      and its checksum are on the release, the tap formula names exactly that asset and checksum, and the app in the asset prints
#      the version and the commit of the tag;
#   4. upgrades this Mac through Homebrew, makes sure that the new daemon runs (`wm daemon start`, `wm daemon reload`) and checks
#      that the installed `wm` and the running daemon are exactly the new version and commit.
#
# --dry-run stops after the checks of step 1 and the dry run of scripts/release.sh; it pushes and publishes nothing, and it only
# shows the changelog entries that a real run would draft (the dry run of scripts/release.sh is skipped then: it needs them).
# --no-install skips step 4 (a release started from a Mac that is not the one that runs wm).
# --check X.Y.Z only runs steps 3 and 4's checks for a version that is published already: it changes nothing.
# It needs `gh` logged in with an account that can write to the repository.
set -euo pipefail

cd "$(dirname "$0")/.."

die() { echo "error: $*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }
usage() { echo "usage: scripts/publish.sh [patch|minor|major|X.Y.Z] [--dry-run] [--no-install] | --check X.Y.Z" >&2; exit 2; }

bump=""
dry=0
install=1
check=""
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) dry=1 ;;
        --no-install) install=0 ;;
        --check) shift; check="${1:-}"; [[ "$check" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage ;;
        -*) usage ;;
        *) [ -z "$bump" ] || usage; bump="$1" ;;
    esac
    shift
done
bump="${bump:-patch}"
case "$bump" in
    patch | minor | major) ;;
    *) [[ "$bump" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage ;;
esac

tap_repo="g4rcez/homebrew-tap"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

declared_version() { sed -n 's/.*wmVersion = "\(.*\)".*/\1/p' Sources/Common/Version.swift; }

# What the release published, read again from GitHub into a clean folder.
verify_published() {
    local version="$1" tag="v$1" asset="wm-$1-macos.tar.gz"
    command -v gh >/dev/null || die "gh is not installed"
    git fetch --quiet origin main --tags
    local tag_commit
    tag_commit="$(git rev-parse -q --verify "$tag^{commit}")" || die "there is no tag $tag"
    short="$(git rev-parse --short=12 "$tag_commit")"
    git merge-base --is-ancestor "$tag_commit" origin/main || die "$tag is not on origin/main"
    echo "tag:     $tag is on main, at $short"

    local assets
    assets="$(gh release view "$tag" --json assets --jq '.assets[].name')" || die "there is no GitHub release $tag"
    grep -qxF "$asset" <<<"$assets" || die "the release $tag has no $asset"
    grep -qxF "$asset.sha256" <<<"$assets" || die "the release $tag has no $asset.sha256"
    gh release download "$tag" -p "$asset" -p "$asset.sha256" -D "$work/release" --clobber
    local sha listed
    sha="$(shasum -a 256 "$work/release/$asset" | cut -d' ' -f1)"
    listed="$(cut -d' ' -f1 < "$work/release/$asset.sha256")"
    [ "$sha" = "$listed" ] || die "the checksum of $asset ($sha) is not the one of its .sha256 ($listed)"
    echo "release: $asset, sha256 $sha"

    # The tap is read from GitHub: brew gets exactly this file.
    local formula
    formula="$(gh api "repos/$tap_repo/contents/Formula/wm.rb" --jq .content | base64 -d)" || die "cannot read the formula of $tap_repo"
    grep -qxF "  url \"https://github.com/g4rcez/wm/releases/download/$tag/$asset\"" <<<"$formula" \
        || die "the tap formula does not point to $tag/$asset"
    grep -qxF "  sha256 \"$sha\"" <<<"$formula" || die "the tap formula has another checksum than the published $asset"
    echo "tap:     Formula/wm.rb serves exactly $tag and that checksum"

    mkdir "$work/app"
    tar -C "$work/app" -xzf "$work/release/$asset"
    local printed
    printed="$("$work/app/wm.app/Contents/MacOS/wm" --version)"
    [ "$printed" = "wm $version (commit $short)" ] || die "the app in $asset says \"$printed\", not \"wm $version (commit $short)\""
    echo "app:     $printed"
}

# Homebrew and the daemon of this Mac against the published version.
check_local() {
    local version="$1"
    command -v brew >/dev/null || die "brew is not installed"
    local installed brew_wm
    installed="$(brew list --versions wm | awk '{print $2}')"
    [ "$installed" = "$version" ] || die "brew has wm ${installed:-none}, not $version: run \`brew update && brew upgrade g4rcez/tap/wm\`"
    brew_wm="$(brew --prefix)/bin/wm"
    [ "$("$brew_wm" version)" = "wm $version (commit $short)" ] \
        || die "the wm of brew says \"$("$brew_wm" version)\", not \"wm $version (commit $short)\""
    echo "brew:    wm $version, $("$brew_wm" version)"
    if status="$("$brew_wm" daemon status 2>/dev/null)"; then
        grep -qxF "wm $version is running" <<<"$status" || die "the daemon runs another version than $version: run \`$brew_wm daemon reload\`"
        grep -qE "^  commit +$short\$" <<<"$status" || die "the daemon runs another build than commit $short: run \`$brew_wm daemon reload\`"
        echo "daemon:  wm $version is running, commit $short"
    else
        echo "daemon:  wm is not running (start it with \`wm daemon start\`)"
    fi
    # A copy of wm that comes first in PATH hides the one of brew: `wm` would still be the old version.
    local first
    first="$(command -v wm || true)"
    if [ -n "$first" ] && [ "$(realpath "$first")" != "$(realpath "$brew_wm")" ]; then
        echo "warning: \`wm\` in your PATH is $first, not the one of brew ($brew_wm); it says: $("$first" version)" >&2
        echo "         \`which -a wm\` lists every copy; remove the old one" >&2
    fi
}

short=""

if [ -n "$check" ]; then
    step "checking wm $check"
    verify_published "$check"
    check_local "$check"
    echo; echo "wm $check is published and installed as it should be"
    exit 0
fi

step "before the release"
[ "$(git branch --show-current)" = "main" ] || die "publish from main"
[ -z "$(git status --porcelain)" ] || die "the working tree is not clean: commit or stash your changes first"
# Users read the changelog as the release notes. Written entries are used as they are; without any, they are drafted from the
# commits, which is a start that the notes of the GitHub release can still be edited from.
preview=0
if ! scripts/changelog.sh check CHANGELOG.md 2>/dev/null; then
    if [ "$dry" = 1 ]; then
        echo "CHANGELOG.md has no entry under ## Unreleased. A real run would draft these from the commits since the latest tag:"
        echo
        scripts/changelog.sh draft CHANGELOG.md --print || die "no commit says what changed for users: write it under ## Unreleased in CHANGELOG.md first"
        preview=1
    else
        echo "CHANGELOG.md has no entry under ## Unreleased: drafting it from the commits since the latest tag"
        scripts/changelog.sh draft CHANGELOG.md || die "write the changes of the new version under ## Unreleased in CHANGELOG.md first"
        git diff --stat -- CHANGELOG.md
        git commit -q -m "docs(changelog): draft the unreleased changes from the commits" -- CHANGELOG.md
        echo "committed: edit CHANGELOG.md and run again to word it yourself (the release notes are the entries as they stand)"
    fi
fi
command -v gh >/dev/null || die "gh is not installed"
[ "$(gh api repos/g4rcez/wm --jq .permissions.push)" = "true" ] \
    || die "the active gh account cannot write to g4rcez/wm: run \`gh auth switch\` (or \`gh auth login\`) first"
[ "$install" = 0 ] || command -v brew >/dev/null || die "brew is not installed (use --no-install to skip the upgrade of this Mac)"

git fetch --quiet origin main --tags
local_head="$(git rev-parse HEAD)"
remote_head="$(git rev-parse origin/main)"
if [ "$local_head" != "$remote_head" ]; then
    [ "$(git merge-base HEAD origin/main)" = "$remote_head" ] || die "main is behind origin/main or has diverged: pull first"
    echo "main is ahead of origin/main by $(git rev-list --count origin/main..HEAD) commit(s):"
    git log --oneline origin/main..HEAD
    if [ "$dry" = 1 ]; then
        echo "dry run: they would be pushed, and then scripts/release.sh would run as a dry run. Nothing changed."
        exit 0
    fi
    git push origin main
fi

step "building (warnings are errors)"
swift build

step "release dry run"
if [ "$preview" = 1 ]; then
    echo "skipped: CHANGELOG.md has no entry yet, and a real run drafts it first"
else
    scripts/release.sh "$bump" --dry-run
fi
[ "$dry" = 0 ] || { echo "dry run: nothing was published"; exit 0; }

step "releasing in CI"
last_run() { gh run list --workflow release.yml --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId // 0'; }
before="$(last_run)"
gh workflow run release.yml --ref main -f bump="$bump"
run="$before"
for _ in $(seq 30); do
    sleep 2
    run="$(last_run)"
    [ "$run" = "$before" ] || break
done
[ "$run" != "$before" ] || die "the Release workflow did not start: see https://github.com/g4rcez/wm/actions/workflows/release.yml"
echo "https://github.com/g4rcez/wm/actions/runs/$run (Ctrl-C stops waiting, not the release)"
gh run watch "$run" --exit-status --interval 15 >/dev/null || die "the release failed: gh run view $run --log-failed"
git pull --quiet --ff-only origin main

version="$(declared_version)"
[ -n "$version" ] || die "no wmVersion in Sources/Common/Version.swift"

step "checking what was published"
verify_published "$version"

if [ "$install" = 1 ]; then
    step "upgrading this Mac"
    # `brew update` fails when any tap on this Mac is broken (a deleted repository, say), even though g4rcez/tap was updated. The release
    # is already published here, so a failed update is a warning: the upgrade below and check_local still prove the new version is in.
    brew update --quiet || echo "warning: brew update failed (see above); upgrading with the taps as they are"
    brew_wm="$(brew --prefix)/bin/wm"
    # Whether wm runs now: the upgrade stops a daemon of 1.2.5 or older, and one of a later version restarts itself.
    daemon_ran=""
    if [ -x "$brew_wm" ] && "$brew_wm" daemon status >/dev/null 2>&1; then daemon_ran=1; fi
    if brew list --versions wm >/dev/null 2>&1; then brew upgrade g4rcez/tap/wm; else brew install g4rcez/tap/wm; fi
    # A daemon that ran is running the new build; one that did not run stays off.
    if [ -n "$daemon_ran" ]; then
        sleep 3
        "$brew_wm" daemon start
        "$brew_wm" daemon reload
        sleep 2
    fi
    check_local "$version"
fi

echo
echo "wm $version is published (tag v$version, commit $short, GitHub release and Homebrew tap)"
