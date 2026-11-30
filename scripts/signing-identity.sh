#!/usr/bin/env bash
# Prints the SHA-1 hash of the certificate that signs wm on this Mac, or nothing when there is none. build-app.sh, the
# Makefile and release.sh all ask here, so that every build picks the same certificate.
#
#   scripts/signing-identity.sh [--release]
#
# 1. The "Developer ID Application" certificate of the team in scripts/signing-team-id, the one of the releases. A local build
#    signed with it has the same designated requirement as a release, so macOS keeps the permissions from one to the other.
# 2. Without it, and without --release, the first "Apple Development" certificate (a Mac of someone else).
# 3. Without both, and without --release, the self-signed "wm Local Dev" certificate of ~/Library/Keychains/wm-local.keychain-db,
#    for local installs only. The keychain is unlocked here with the password in wm-local.password next to it.
set -euo pipefail
cd "$(dirname "$0")"

team="$(tr -d '[:space:]' < signing-team-id 2>/dev/null || true)"
identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"

identity=""
if [ -n "$team" ]; then
    identity="$(awk -v team="($team)\"" '/"Developer ID Application: / && index($0, team) { print $2; exit }' <<<"$identities")"
fi
if [ -z "$identity" ] && [ "${1:-}" != "--release" ]; then
    identity="$(awk '/"Apple Development: / { print $2; exit }' <<<"$identities")"
fi
keychain="$HOME/Library/Keychains/wm-local.keychain-db"
if [ -z "$identity" ] && [ "${1:-}" != "--release" ] && [ -f "$keychain" ]; then
    password="${keychain%.keychain-db}.password"
    # A reboot locks the keychain. Nothing but the hash may go to stdout.
    if [ -f "$password" ]; then security unlock-keychain -p "$(cat "$password")" "$keychain" >&2 || true; fi
    # No -v: a self-signed certificate is not "valid" to macOS, but codesign signs with it.
    identity="$(security find-identity -p codesigning "$keychain" 2>/dev/null | awk '/"wm Local Dev"/ { print $2; exit }' || true)"
fi
[ -z "$identity" ] || echo "$identity"
