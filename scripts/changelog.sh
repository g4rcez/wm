#!/usr/bin/env bash
# The Unreleased section of CHANGELOG.md, for a release.
#   scripts/changelog.sh check <file>             fails unless Unreleased has at least one entry; warns about an Added entry
#                                                 without a link to the docs
#   scripts/changelog.sh notes <file>             prints the entries of Unreleased (the release notes)
#   scripts/changelog.sh stamp <file> <version>   renames Unreleased to the version and today, with a new empty Unreleased above
#   scripts/changelog.sh draft <file> [--print]   writes entries under Unreleased from the commits since the latest tag (--print
#                                                 only shows them); fails when no commit says what changed for users
set -euo pipefail

mode="${1:-}"
file="${2:-}"
[ -f "$file" ] || { echo "error: no changelog at '$file'" >&2; exit 1; }

notes() {
    awk '/^## Unreleased[[:space:]]*$/ { inside = 1; next } /^## / { inside = 0 } inside' "$file"
}

# The entries of the commits since the latest tag, in the sections of this file. Only the commits that change what users see count:
# `feat` is Added, `fix` is Fixed, `perf`, `refactor` and any breaking change (`type!:`) are Changed. Docs, tests, chores and
# the release commits are left out. A scope becomes the bold lead of the entry: `fix(select): start a word...` is
# `- **select:** start a word...`.
draft() {
    local since range subject type scope breaking text entry
    local added="" changed="" fixed=""
    local pattern='^([a-z]+)(\(([^)]*)\))?(!)?:[[:space:]]*(.+)$'
    since="$(git describe --tags --abbrev=0 2>/dev/null || true)"
    range="${since:+$since..}HEAD"
    while IFS= read -r subject; do
        [[ "$subject" =~ $pattern ]] || continue
        type="${BASH_REMATCH[1]}"
        scope="${BASH_REMATCH[3]}"
        breaking="${BASH_REMATCH[4]}"
        text="${BASH_REMATCH[5]}"
        text="${text%.}"
        if [ -n "$scope" ]; then
            entry="- **$scope:** $text."
        else
            entry="- $(printf '%s' "${text:0:1}" | tr '[:lower:]' '[:upper:]')${text:1}."
        fi
        if [ -n "$breaking" ]; then
            changed="$changed$entry"$'\n'
            continue
        fi
        case "$type" in
            feat) added="$added$entry"$'\n' ;;
            fix) fixed="$fixed$entry"$'\n' ;;
            perf | refactor) changed="$changed$entry"$'\n' ;;
        esac
    done < <(git log --no-merges --reverse --format=%s "$range")
    [ -n "$added$changed$fixed" ] || return 1
    [ -z "$added" ] || printf '### Added\n\n%s\n' "$added"
    [ -z "$changed" ] || printf '### Changed\n\n%s\n' "$changed"
    [ -z "$fixed" ] || printf '### Fixed\n\n%s\n' "$fixed"
}

case "$mode" in
check)
    notes | grep -q '^- ' || { echo "error: the Unreleased section of $file has no entry: say what changed for users" >&2; exit 1; }
    # The site makes the page of the version from these entries: a new feature points to its docs. A warning only, because `draft`
    # cannot know the page.
    notes | awk '
        function flush() { if (entry != "" && entry !~ /https:\/\/wm\.garcez\.dev\/docs\//) print "warning: no link to the docs: " entry }
        /^### / { flush(); entry = ""; added = ($2 == "Added"); next }
        /^- / { flush(); entry = added ? $0 : ""; next }
        entry != "" && NF { sub(/^ +/, ""); entry = entry " " $0 }
        END { flush() }' >&2
    ;;
notes)
    notes | sed -e '/./,$!d'
    ;;
draft)
    body="$(mktemp)"
    trap 'rm -f "$body"' EXIT
    draft > "$body" || {
        echo "error: no commit since the latest tag (feat, fix, perf, refactor) says what changed for users: write it under Unreleased in $file" >&2
        exit 1
    }
    if [ "${3:-}" = "--print" ]; then
        cat "$body"
        exit 0
    fi
    tmp="$(mktemp)"
    awk -v body="$body" '
        !done && /^## Unreleased[[:space:]]*$/ {
            print; print ""
            while ((getline line < body) > 0) print line
            done = 1; skip = 1; next
        }
        skip && /^[[:space:]]*$/ { skip = 0; next }
        { skip = 0; print }' "$file" > "$tmp"
    grep -q '^## Unreleased' "$file" || { rm -f "$tmp"; echo "error: $file has no ## Unreleased heading" >&2; exit 1; }
    mv "$tmp" "$file"
    ;;
stamp)
    version="${3:-}"
    [ -n "$version" ] || { echo "error: stamp needs a version" >&2; exit 1; }
    today="$(date +%Y-%m-%d)"
    tmp="$(mktemp)"
    awk -v heading="## $version - $today" '
        !done && /^## Unreleased[[:space:]]*$/ { print "## Unreleased"; print ""; print heading; done = 1; next }
        { print }' "$file" > "$tmp"
    mv "$tmp" "$file"
    ;;
*)
    echo "usage: scripts/changelog.sh check|notes|draft|stamp <file> [version|--print]" >&2
    exit 2
    ;;
esac
