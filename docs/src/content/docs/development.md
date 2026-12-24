---
title: "Development"
description: "Build, test and work on wm itself."
group: Guides
order: 2
---
```sh
timeout 600 swift test      # unit tests: layout engines, geometry, Lua host, IPC, command parsing
./build-app.sh debug        # a debug build of the app bundle
```

`make` lists the same tasks: `make deps` checks the toolchain, `make test` runs the tests with a timeout, `make version-check`
checks that `Version.swift` is the latest tag, `make install` builds, signs and installs the app, and `make publish` releases a
new version ([Releases and signing](#releases-and-signing)). CI runs the tests, the
version check and a release build on every push.

The app icon is `assets/icon-windows.svg`. `assets/make-icns.sh` makes `bundle/wm.icns` from it. It needs `rsvg-convert`,
`magick` and `iconutil`. `build-app.sh` copies the icns into the app. Run the script again when the SVG changes.

The [Playground](/playground) is `docs/src/pages/playground.astro`; its examples and the Lua that it writes are in
`docs/src/lib/playground.ts`. After a change there, or to the config API, run `swift build`, then `pnpm check:playground`
in `docs/`: it loads each generated config with `wm config check`.

`types/symbols.lua` lists the SF Symbols, so editors complete the icons of the [bar](/docs/bar). `scripts/sf-symbols.sh`
writes it from the macOS that runs it; run it again after a macOS update adds symbols.

A compiler warning is an error in every target, the tests too (`treatAllWarnings` in `Package.swift`). Only the vendored Lua is
left out. A newer Swift or Xcode can add warnings: fix them, so that CI and a build from source keep passing.

| Target | Role |
|---|---|
| `CLua` | Vendored Lua 5.4.9 |
| `Common` | IPC (length-prefixed JSON over a unix socket), command table, help, URL parsing and shell completion |
| `Core` | Pure layout engines, animator, gaps, navigation, the geometry of the overview. No AppKit. |
| `Scripting` | Lua host, chords, binds, gestures, config validation |
| `Platform` | Accessibility threads, displays, event tap, overlays, SkyLight reader |
| `PrivateApi` | C bindings to private macOS functions (SkyLight, MultitouchSupport), loaded at run time |
| `Cheatsheet` | The key sheet of `wm cheatsheet`, for the terminal and the panel |
| `App` | `wmd`: window manager state, commands, config, menu bar, URL handler |
| `Cli` | `wm` |

## Releases and signing

Releases are made on the Mac that holds the Developer ID certificate, not in CI. Commit your changes, write them under
`## Unreleased` in `CHANGELOG.md` (or leave it empty: `make publish` drafts it, below), then run `make publish` (`BUMP=minor`, `BUMP=major` or `BUMP=1.4.0` instead of the default
`patch`). It does all of it, and stops at the first thing that is wrong:

1. checks that you are on `main` with a clean tree, pushes the commits that `origin` does not have yet and builds (warnings are
   errors). When `## Unreleased` has no entry, it drafts one from the commits since the latest tag and commits `CHANGELOG.md`
   (`docs(changelog): draft the unreleased changes from the commits`), so that a release does not stop for that. `feat` becomes
   *Added*, `fix` becomes *Fixed*, `perf`, `refactor` and a breaking change (`type!:`) become *Changed*, and the scope leads the
   entry in bold: `fix(select): start a word at its first letter` is `- **select:** start a word at its first letter.`. Docs, tests,
   chores and release commits are left out, and with no commit left the release stops and asks you to write the entry. Entries that
   you wrote are never replaced. The draft is a start: word the entries yourself under `## Unreleased` before the release for notes
   that say more;
2. runs `scripts/release.sh` as a dry run and then for real (below);
3. checks what was published, with fresh downloads: the tag is on `main`, the asset and its checksum are on the GitHub release,
   the formula in the tap names exactly that asset and checksum, and the app in the asset prints `wm X.Y.Z (commit <hash>)` for
   the commit of the tag;
4. upgrades this Mac with `brew upgrade g4rcez/tap/wm`, makes sure that the new daemon runs (`wm daemon start`, `wm daemon reload`) and checks that the
   installed `wm` and the running daemon are that version and commit. It warns when another copy of `wm` comes first in `PATH`.

`make publish DRY_RUN=1` stops after the dry run of `release.sh` and publishes nothing; when the changelog has no entry it only
shows the draft that a real run would commit, and skips that dry run, which needs the entries. `make publish INSTALL=0` skips step 4.
`scripts/publish.sh --check X.Y.Z` runs the checks of steps 3 and 4 for a version that is published already and changes nothing.

The site makes the [changelog](/changelog), the page of each version (`/changelog/vX.Y.Z`) and the versions on the landing page from
`CHANGELOG.md`, when the push of the release deploys it. Give each entry under `### Added` a link to its docs page, such as
`See [Tab groups](https://wm.garcez.dev/docs/layouts#tab-groups).`: `scripts/changelog.sh check` warns about an entry without one, and
`pnpm build` in `docs/` fails when a link names a page or a heading that does not exist.

`scripts/release.sh patch|minor|major|X.Y.Z` is the step in the middle, and can be run alone:

1. checks that `main` is clean and in sync, that the certificate and the notarization credentials work, that `gh` is logged in,
   and that `CHANGELOG.md` has an entry under `## Unreleased` (`scripts/changelog.sh check`);
2. runs the tests, renames `## Unreleased` to the version, bumps `Version.swift` and commits both (`chore(release): vX.Y.Z`),
   before the build, so that the commit is the one the tag will point to. Until the push, a failure takes that commit back;
3. builds a universal `wm.app` with `build-app.sh` and signs it with the Developer ID certificate, the hardened runtime and a
   secure timestamp, without the debug symbols (they name your folders). `build-app.sh` writes the commit to `WMCommit` in the
   Info.plist, and `wm version` prints it: `wm X.Y.Z (commit <12 characters>)`;
4. checks the signature, sends the app to Apple to be notarized and staples the ticket to it. It waits up to 2 hours for
   Apple (`NOTARY_TIMEOUT=4h` waits longer); without an answer, nothing is published;
5. packs the app and runs `scripts/verify-release.sh` on the archive, before anything is published; the app of the archive must
   print the version and the commit of the release;
6. tags the release commit, pushes and creates the GitHub release with `wm-<version>-macos.tar.gz` (and its `.sha256`); the notes
   are the changelog section, followed by the generated list of commits;
7. downloads the asset again, and only when it is the verified file writes `Formula/wm.rb` of `g4rcez/homebrew-tap` from
   `scripts/wm.rb.in`. Change the formula there, not in the tap. It then reads the formula back from GitHub and stops with an
   error unless it names exactly the URL and the checksum of this release, so users get this version and no other.

`--dry-run` stops after the checks of step 1.

### What a release asserts

`scripts/verify-release.sh <archive>` fails, and so does the release, unless:

- `wm.app` has exactly the designated requirement of `scripts/designated-requirement`;
- the signature is intact, Gatekeeper sees a notarized Developer ID app and the ticket is stapled;
- the app of the archive prints `wm <version> (commit <hash>)` for the commit of the release;
- the owners in the archive are `root:wheel`, and it contains no home folder, user name or computer name of the release Mac.

`brew test wm` checks the installed app: the signature is intact, it is of the pinned team, the notarization ticket is
there and `wm --version` says the version of the formula. Gatekeeper does not run in the sandbox of the test. To ask it, run
`spctl --assess --type execute --verbose "$(brew --prefix)/opt/wm/wm.app"`.

A Developer ID signature is public: every copy of the app carries the name on the certificate (for an individual membership,
your legal name), the country and the Team ID.

### Set up a release Mac

You need a paid Apple Developer Program membership. Do these once.

1. Make a **Developer ID Application** certificate (only the Account Holder can): Xcode > Settings > Accounts, select the team,
   Manage Certificates, `+`, Developer ID Application. `make identities` must then list it. An "Apple Development" certificate
   does not work for a release.
2. Write the Team ID, the 10 characters in parentheses at the end of the certificate name, to `scripts/signing-team-id`, and
   commit the file.
3. Make an app-specific password at [account.apple.com](https://account.apple.com) (Sign-In and Security), then save the
   notarization credentials in your keychain. The command asks for the password:

   ```sh
   xcrun notarytool store-credentials wm-notary --apple-id "<your Apple ID>" --team-id "<Team ID>"
   ```

To release from another Mac, export the certificate with its private key from Keychain Access (a `.p12`), import it there, and
run step 3 again. Keep that `.p12` and its password somewhere safe, and never commit them.

### Permissions across releases

macOS keeps the Accessibility and Screen Recording grants of an app by its designated requirement. For a Developer ID signature it
names the bundle id and the Team ID. It is the same for every release, also after the certificate is renewed: users grant the
permissions once, and `brew upgrade wm` is all an update needs. `scripts/signing-team-id` picks the
certificate, `scripts/designated-requirement` pins the requirement, and the release stops when the app has another one. A new
team or bundle id makes every user grant the permissions again: change the pin only when you mean that.

### Signing of local builds

`scripts/signing-identity.sh` picks the certificate for `build-app.sh`, `make install`, `scripts/make-dmg.sh` and the release:

1. the Developer ID Application certificate of the team in `scripts/signing-team-id`;
2. without it, the first "Apple Development" certificate (not for a release);
3. without both, the self-signed "wm Local Dev" certificate of `~/Library/Keychains/wm-local.keychain-db` (not for a
   release). The script unlocks that keychain with the password in `wm-local.password`, next to it. The keychain must be in
   your search list (`security list-keychains`). Any program of your user can read the password and sign with the certificate;
4. without any, `build-app.sh` signs ad hoc and `make install` stops.

`CODESIGN_IDENTITY` overrides the choice. On the release Mac, a local build and a release have the same designated requirement,
so the permissions stay when you go from `make install` to the Homebrew install and back. A local build has no secure timestamp
and works without the network. Only the release asks for one (`TIMESTAMP=1`) and is notarized.

The first time `codesign` uses the key, macOS asks for access: choose **Always Allow**.

### Hardened runtime

A release build of `build-app.sh` signs with the hardened runtime and `bundle/wm.entitlements`:

| Entitlement | Why |
|---|---|
| `com.apple.security.automation.apple-events` | The palette reads and selects browser tabs with Apple events |
| `com.apple.security.cs.disable-library-validation` | A config can `require` a Lua C module that someone else signed. By default `package.cpath` is only the config folder (`?.so`), so no module loads from a shared folder; a config that wants another one sets `package.cpath` |

A new use of a protected resource (camera, microphone, location) needs its entitlement there and its usage text in
`bundle/Info.plist`. A debug build has no hardened runtime, so that `lldb` can attach.

The engines are plain values with no AppKit, so most behavior has a test with literal frames. The parts that need a real
screen (overlays, the event tap, window moves) were checked by running the daemon.
