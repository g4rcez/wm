# wm

## Build

A task is not done while the code has a compile warning or error. `Package.swift` makes every warning an error (except in the
vendored Lua). Before you finish, run `swift build` and `timeout 600 swift test` and see both pass. Fix a warning at its cause; do
not turn the setting off.

## Documentation

A new or changed feature is not done until its docs are done. In the same change, update every place that describes it:

- the page in `docs/src/content/docs/` (and the README section that links to it);
- `types/wm.lua` for a Lua API or `wm.config` key (a test checks that every config key is described);
- `Sources/Common/CommandSpec.swift` for a command, its flags or its help text;
- the user's sample config, when the feature has config keys, only if the user asks for it.

Say in the final answer which docs you changed. If a feature needs no docs, say why.

## Delivery

- Commit and push when asked, in small commits by topic. Run `swift build` and `timeout 600 swift test` first.
- To release, run `make publish BUMP=patch` (or `minor`, `major`, `X.Y.Z`). It needs a clean `main` and an entry under `## Unreleased` in `CHANGELOG.md`, and it signs, notarizes, tags, publishes the GitHub release, updates the Homebrew tap and upgrades this Mac. Run `make publish DRY_RUN=1` first. Do not run the steps of `scripts/publish.sh` by hand.
- For every new version, before `make publish`: give each `### Added` entry under `## Unreleased` a link to its docs page
  (`See [Tab groups](https://wm.garcez.dev/docs/layouts#tab-groups).`), then run `pnpm build` in `docs/`, which fails on a link to a page or
  heading that does not exist. The site makes `/changelog`, `/changelog/vX.Y.Z` and the versions on the landing page from
  `CHANGELOG.md`; do not write those pages by hand. After the release, check that `https://wm.garcez.dev/changelog/vX.Y.Z` answers.
- A fix for a user bug report gets a test that fails before the fix. The same bug came back before (brew update and Accessibility permission, `layout balance`).
