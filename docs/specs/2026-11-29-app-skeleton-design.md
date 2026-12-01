# App skeleton design

2026-11-29. Status: approved 2026-12-01, with the bundle ID `app.lastbyte.LastByte` and the proposed README wording.

## Intent

Prove the whole path from source code to an installed release that updates itself, before any v0.1 feature exists. When v0.1 is ready, shipping it should mean bumping a version and running one script.

The Apple Developer Program enrollment is pending. Everything that doesn't need a Developer ID certificate gets built now. Signing and notarization are written but stay inactive until the certificate and the notary credentials exist on this Mac.

## Goals

1. An Xcode project in this repo that builds LastByte: a menu bar app with no Dock icon, for macOS 15 and later, in Swift 6.
2. Sparkle updates. There's a "Check for Updates…" menu item. The feed is `https://lastbyte.app/appcast.xml`, updates are EdDSA-signed, and Sparkle asks the user before its first automatic check.
3. `scripts/release.sh`. It builds, signs, notarizes, staples and zips the app, signs the update for Sparkle, writes the new appcast entry into the website's repo and creates a draft GitHub release. Without a Developer ID identity it runs in **local mode** (see Release script).
4. A test target with one passing test, so `xcodebuild test` works from day one.
5. The app's docs move here from the website's repo: the product glossary, the spike reports and code, an `AGENTS.md`, and the issue-tracker conventions.

## Non-goals

- Any v0.1 feature: enumeration, FSEvents, progress, ETA, keep-awake, notifications, launch at login, the TN3150 download opt-out, onboarding.
- The app icon. The skeleton uses a placeholder SF Symbol.
- Homebrew cask, CI, `CONTRIBUTING.md`, the support platform, a Mac App Store build.
- The privacy page update, which happens before the first release in the website's repo.
- Delta updates.

## Anti-goals

The skeleton has failed, even if it builds, if any of these happen:

- LastByte makes a network request before the user agrees to update checks.
- An update check sends anything beyond Sparkle's plain feed request. The system profile stays off.
- The release script can publish a build that isn't Developer ID signed, notarized and stapled.
- A secret lands in git: the EdDSA private key, notary credentials or an app-specific password. All of them live only in the login Keychain.
- The release script pushes the website's `master`. Pushing `master` deploys the site, and the human decides when that happens.

## Constraints

- macOS 15 and later, not sandboxed, Hardened Runtime, Developer ID (decided in the website repo's `docs/decision.md` → Distribution).
- This repo is public under MIT. Commit no personal details: home paths, Apple ID, email addresses.
- The website is a separate, private repo served by Cloudflare Pages. Every push to its `master` deploys it. The appcast file lives there at `site/appcast.xml`.
- Xcode 27.2 on the build Mac. Sparkle 2.10.1 is the latest stable release (2.11.0 is in beta).
- Polish is the primary language for user-facing copy, and English is the fallback. Labels follow `GLOSSARY.md`.

## Approaches

| | Approach | Trade-off |
|---|---|---|
| **A (picked)** | Committed Xcode project, Sparkle via Swift Package Manager, bash release script calling Apple's and Sparkle's tools | Contributors need only Xcode. Xcode embeds and signs Sparkle's framework and helpers in the right order. |
| B | XcodeGen or Tuist spec, project generated | Cleaner diffs, but every contributor installs another tool. Project-file conflicts are rare with one maintainer. |
| C | Swift package plus a hand-built bundle, like the spikes | No project file, but Sparkle's parts must be copied and signed inside-out by hand. That's the most fragile step in the pipeline. |

The human left the how to the agent, so A is the agent's call. Fastlane was also ruled out, because it adds a Ruby toolchain for steps that are a few `xcrun` calls each.

## Decided

### Decided by the human (2026-11-29)

- **The feed lives on lastbyte.app**, at `https://lastbyte.app/appcast.xml`, served from the website's repo. Every installed copy keeps this URL, and an owned domain can change hosts without stranding them.
- **Sparkle asks before checking.** `SUEnableAutomaticChecks` is left out of `Info.plist`, so Sparkle's default applies: on the second launch it asks whether to check automatically. Nothing is requested before the user says yes, or picks "Check for Updates…".

### Decided by the agent (open to correction)

- **Bundle ID** `app.lastbyte.LastByte`. The spikes used `app.lastbyte.spike00N`.
- **Build settings in xcconfig files**, so they show up readably in diffs:
  - `Config/Shared.xcconfig`: bundle ID, deployment target 15.0, Swift 6 language mode, Hardened Runtime.
  - `Config/Version.xcconfig`: `MARKETING_VERSION` (semver, starting at `0.0.1`) and `CURRENT_PROJECT_VERSION` (an integer that goes up by 1 every release, because Sparkle compares it).
- **No generator spec is committed.** How the `.xcodeproj` is first created is up to the builder. Building it must need nothing but Xcode. Use folder-synchronized groups, so adding a file doesn't edit the project file.
- **Sparkle** comes in through Swift Package Manager, from version 2.10.1 up to the next major, with `Package.resolved` committed.
- **Info.plist keys:** `LSUIElement` = YES, `SUFeedURL`, `SUPublicEDKey`, and `SUEnableSystemProfiling` = NO, set explicitly even though it's Sparkle's default.
- **Signing settings:** Debug signs to run locally. Release uses manual signing with "Developer ID Application". `DEVELOPMENT_TEAM` stays empty until enrollment is approved, then gets committed (a Team ID isn't secret: every signed app shows it).
- **Entitlements:** an empty `LastByte.entitlements`, with no sandbox, like the spikes' unsandboxed runs.
- **Localization:** one String Catalog (`Localizable.xcstrings`), with English as the development language and a Polish translation. Polish strings ship in the same commit as English ones.
- **Placeholder icon:** the SF Symbol `arrow.up.arrow.down.circle`. The `icloud` symbols are left out, because Apple restricts them to referring to iCloud itself.
- **The release artifact** is `LastByte-<version>.zip`, made with `ditto -c -k --keepParent`. Sparkle and Homebrew casks both take a zip.
- **Release notes** are a short HTML file per release, embedded in the appcast entry, so showing them makes no extra request. English and Polish versions use `xml:lang`. The same notes go into the GitHub release.
- **Sparkle's command-line tools** (`generate_keys`, `sign_update`, `generate_appcast`) come from the Swift package's artifacts, so their version always matches the linked framework.
- **ADR 0001 in this repo** records the feed and the ask-first rule, because the feed URL can't be changed cheaply once copies are installed. This repo numbers its ADRs on its own, starting at 0001.

## The app

```
 ⇅  (menu bar)
 ┌──────────────────────────────┐
 │ LastByte 0.0.1 (1)           │  disabled label
 │ Check for Updates…           │
 │ ──────────────────────────── │
 │ Quit LastByte                │
 └──────────────────────────────┘
```

Polish: „Sprawdź aktualizacje…” and „Zakończ LastByte”.

Files:

```
LastByte.xcodeproj
LastByte/
  LastByteApp.swift        MenuBarExtra and the menu
  Updater.swift            wraps SPUStandardUpdaterController for SwiftUI
  Localizable.xcstrings
  LastByte.entitlements
  Info.plist
LastByteTests/
  VersionTests.swift       one test: the bundle reports the version from Version.xcconfig
Config/
  Shared.xcconfig
  Version.xcconfig
scripts/
  release.sh
  ExportOptions.plist      method developer-id
release-notes/
  0.0.1.html
```

## Release script

`scripts/release.sh` runs on the maintainer's Mac. `LASTBYTE_SITE_REPO` points at a checkout of the website's repo.

1. **Preflight.** It stops with a clear message unless:
   - the working tree is clean and on `main`,
   - the tag `v<MARKETING_VERSION>` doesn't exist yet,
   - `CURRENT_PROJECT_VERSION` is greater than every build in the current appcast (a missing appcast counts as no builds),
   - `release-notes/<version>.html` exists.
2. **Mode.** If `security find-identity -v -p codesigning` lists a "Developer ID Application" identity and `xcrun notarytool history --keychain-profile lastbyte-notary` succeeds, the mode is **release**. Otherwise it's **local**. `--local` forces local mode.
3. **Build.** `xcodebuild archive`, Release configuration.
4. **Sign.**
   - Release mode: `xcodebuild -exportArchive` with `ExportOptions.plist`.
   - Local mode: take the `.app` from the archive and sign it ad hoc, inside-out.
   - Both modes then run `codesign --verify --deep --strict`.
5. **Notarize** (release mode only):
   1. zip the app,
   2. `xcrun notarytool submit --keychain-profile lastbyte-notary --wait`,
   3. `xcrun stapler staple`,
   4. `spctl --assess -vv`,
   5. zip again for distribution.
6. **Stop here in local mode.** Print the zip's path and what's missing for release mode: the identity, the notary profile, or both.
7. **Appcast.** Sign the zip with Sparkle's EdDSA key from the login Keychain. Add a new item to `$LASTBYTE_SITE_REPO/site/appcast.xml`, keeping every earlier item. The download URL is `https://github.com/macprzepiora/lastbyte/releases/download/v<version>/LastByte-<version>.zip`. Whether this uses `generate_appcast` or `sign_update` plus the script's own XML is up to the builder. The item carries `sparkle:minimumSystemVersion` 15.0.
8. **Draft GitHub release.** `gh release create v<version> --draft` with the zip and the notes.
9. **Print the publish order**, because a draft release's file can't be downloaded:
   1. publish the GitHub release,
   2. commit `site/appcast.xml` on a branch in the website's repo,
   3. the human merges and pushes `master`, which makes the update live.

### One-time setup

| Step | Who | When |
|---|---|---|
| `generate_keys` creates the EdDSA key pair in the login Keychain. The public key goes into `SUPublicEDKey`. | agent | now |
| Back up the private key: `generate_keys -x <file>` into a password manager, then delete the file. Losing the key means installed copies can't be updated. | human | now |
| Create the "Developer ID Application" certificate. | human | after enrollment is approved |
| `xcrun notarytool store-credentials lastbyte-notary` with an app-specific password. | human | after enrollment is approved |
| Commit `DEVELOPMENT_TEAM`. | agent | after enrollment is approved |

## Website repo changes

On a branch in the website's repo, merged whenever the human chooses:

- `site/appcast.xml` with an empty channel, so "Check for Updates…" says LastByte is up to date instead of reporting a missing feed.
- `GLOSSARY.md` keeps the Business section (User and Core query). It links to this repo's `GLOSSARY.md` for product terms and the Polish copy conventions, so they're written down once.
- The moved spike reports and code are deleted there. `docs/status.md` and `docs/decision.md` link to their new home here.
- `docs/decision.md` → Distribution → Trust: "never phones home" becomes the wording below.

## Docs moving to this repo

- **`GLOSSARY.md`**: Directions, Sync state, Polish UI terms with the Polish copy conventions, Product, Distribution, and User. Core query stays in the website's repo.
- **`docs/spikes/`**: the README and the reports for spikes 001 and 002. **`spikes/`**: their throwaway code, unchanged, so the reports' evidence can be checked. Before committing, check both for personal details.
- **`AGENTS.md`**: what the repo is, how to build, test and release, the glossary and ADR pointers, and the rule that this repo is public.
- **`docs/agents/`**: the issue-tracker, triage-label and domain docs, pointed at this repo's issues.
- **ADRs:** the website repo's ADR 0001 (free and open source) stays there, because it's a business decision. This repo starts its own ADRs with the feed decision.

## README wording

The README currently says "No account and no analytics. The app never phones home." That stops being true once Sparkle exists. Proposed:

> No account and no analytics. The only thing LastByte asks the internet is whether a new version is out, and only after you allow it.

The Status section says "There's no code here yet." Proposed:

> The code is a skeleton so far: a menu bar app that can update itself, with no features yet. The first release, v0.1, is planned for early 2027 and covers both uploads and downloads.

## Verification

Done for the skeleton means all of these pass:

- `xcodebuild -scheme LastByte build` and `xcodebuild -scheme LastByte test`.
- Launching the app shows the menu bar item and the menu, with no Dock icon. The Polish menu shows with the system language set to Polish (`-AppleLanguages "(pl)"`).
- On first launch nothing goes out on the network. Checked with `nettop -p <pid>` or Little Snitch while the app idles for 2 minutes.
- "Check for Updates…" opens Sparkle's window. Until the empty feed is live it shows Sparkle's feed error, which is expected.
- `scripts/release.sh --local` makes an ad-hoc-signed zip, passes `codesign --verify --deep --strict`, and stops with the list of what's missing.
- No secrets in git: no private key, no notary password.

After enrollment is approved, a separate task proves the full loop. Release 0.0.1 and 0.0.2 to a test feed, install 0.0.1, and update it to 0.0.2 through Sparkle. Sparkle checks that both builds are signed by the same team, so ad-hoc builds can't prove this.

## Left to the builder

- How the Xcode project is first created.
- `generate_appcast` versus `sign_update` plus the script's own XML.
- The exact `xcodebuild` flags, DerivedData location, and where the script keeps build output (under `build/`, git-ignored).
- The test feed for the post-enrollment loop.
