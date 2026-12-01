# LastByte

A free, open-source (MIT) macOS menu bar app that shows how long iCloud Drive still needs to upload or download files, and keeps the Mac awake until it's done. Swift 6, macOS 15+, not sandboxed, Sparkle for updates. The code is a skeleton so far; v0.1 features come later.

## Public repo

Everything committed here is public. Commit no secrets, home paths, Apple ID, email addresses (except `hello@lastbyte.app`) or AI attribution lines, and never name or link the website's repo itself or its URL; refer to it as "the website's repo", and to site pages as `https://lastbyte.app/...`. Paths inside the website checkout (for example `site/appcast.xml`) may be named where a script or doc needs them. The release secrets (EdDSA key, notary credentials) live only in the login Keychain.

## Commands

- Test: `xcodebuild test -scheme LastByte -destination 'platform=macOS' -derivedDataPath build/DerivedData`
- Release-library tests: `scripts/tests/release-lib.test.sh`
- Local release build (ad hoc signed, nothing notarized or staged): `scripts/release.sh --local`
- Real release: `LASTBYTE_SITE_REPO=<path to a checkout of the website's repo> scripts/release.sh`. It never pushes the website's repo; the human decides when the site deploys.

## Conventions

- Work on a feature branch. The human says "merge and push".
- Every user-facing string has English and Polish in `Localizable.xcstrings`, in the same commit, worded per `GLOSSARY.md`.
- Commit messages are plain: a subject and an optional body, no attribution lines.
- Versions live in `Config/Version.xcconfig`; `CURRENT_PROJECT_VERSION` goes up by 1 every release.

## Where things are

- `GLOSSARY.md`: the product's terms. Use them in code, copy, issues and docs; check it before naming any user-facing concept.
- `docs/adr/`: decisions that are costly to reverse. Read those touching the area you change, and surface any conflict. Numbering starts at 0001.
- `docs/specs/` and `docs/plans/`: the design spec and implementation plan for each piece of work.
- `docs/spikes/` and `spikes/`: throwaway experiments on iCloud observability. The reports hold the evidence; the code is never a starting point.

## Agent skills

### Issue tracker

Issues live in GitHub Issues (`macprzepiora/lastbyte`), via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.
