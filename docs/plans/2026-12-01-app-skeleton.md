# App Skeleton Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a LastByte menu bar app that updates itself through Sparkle, plus a release script that can only publish notarized builds. Then move the app's docs into this repo.

**Architecture:** A committed Xcode project with an app target and a hosted unit-test target. Build settings live in xcconfig files. Sparkle comes in through Swift Package Manager and is wrapped for SwiftUI. `scripts/release.sh` orchestrates the release and gets its testable logic from `scripts/release-lib.sh`. The appcast lives in the website's repo, which the script edits but never pushes.

**Tech Stack:** Swift 6, SwiftUI `MenuBarExtra`, Swift Testing, Sparkle 2.10.1, Xcode 27.2, bash, `gh`.

**Spec:** `docs/specs/2026-11-29-app-skeleton-design.md`

## Global Constraints

- Deployment target macOS 15.0. Swift 6 language mode. Not sandboxed. Hardened Runtime on in Release.
- Bundle ID `app.lastbyte.LastByte`.
- Sparkle from `https://github.com/sparkle-project/Sparkle`, version 2.10.1 up to the next major, with `Package.resolved` committed.
- `SUFeedURL` is `https://lastbyte.app/appcast.xml`. `SUEnableAutomaticChecks` is absent from Info.plist. `SUEnableSystemProfiling` is NO.
- `MARKETING_VERSION` 0.0.1 and `CURRENT_PROJECT_VERSION` 1, in `Config/Version.xcconfig`.
- Every user-facing string has English and Polish, in the same commit, worded per `GLOSSARY.md`.
- This repo is public. No secrets, no home paths, no Apple ID, no email addresses, no AI attributions in commits, code or docs.
- The release script never pushes the website's repo and never publishes a build that isn't Developer ID signed, notarized and stapled.
- Commit on branch `skeleton` as you go. Push nothing. The human says "merge and push".

## Review Focus

1. **A release run on a dirty tree, on a branch other than `main`, or with a version or build that was already used** must stop before building. Task 3 tests this.
2. **`LASTBYTE_SITE_REPO` unset or pointing at the wrong folder** must stop at preflight, not after a 5-minute notarization. Task 3 tests this.
3. **An appcast that already has items** gets the new item first, with every earlier item left byte for byte. **A missing appcast** is created with an empty channel. Task 3 tests this.
4. **A Mac with no Developer ID identity, or with one but no notary profile,** runs in local mode and never reaches the appcast or GitHub steps. Task 3 tests this with stubbed `security` and `xcrun`.
5. **The first launch of a fresh install** makes no network request. Task 2 tests the Info.plist keys, and Task 6 checks with `nettop`.

---

### Task 1: Menu bar app that builds, launches and speaks Polish

**Files:**
- Create: `LastByte.xcodeproj` (app target `LastByte` and hosted unit-test target `LastByteTests`, both using folder-synchronized groups)
- Create: `Config/Shared.xcconfig`, `Config/Version.xcconfig`
- Create: `LastByte/LastByteApp.swift`, `LastByte/MenuContent.swift`, `LastByte/AppVersion.swift`
- Create: `LastByte/Info.plist`, `LastByte/LastByte.entitlements` (empty dict), `LastByte/Localizable.xcstrings`
- Create: `LastByteTests/AppVersionTests.swift`, `LastByteTests/LocalizationTests.swift`
- Modify: `.gitignore` (add `build/`, `xcuserdata/`, `.DS_Store`)

**Interfaces:**
- Produces: `enum AppVersion { static var marketing: String; static var build: String; static var label: String }`, where `label` is `"LastByte \(marketing) (\(build))"`.
- Produces: `struct MenuContent: View`, which later tasks add items to.
- Produces: the shared scheme `LastByte`, which runs `LastByteTests` on test.

- [ ] **Step 1: Create the project.** Either hand-write the project file or generate it once. Commit no generator spec, and make sure building needs only Xcode. Both targets take their base configuration from `Config/Shared.xcconfig`, which includes `Version.xcconfig`. Set `INFOPLIST_FILE`, `CODE_SIGN_ENTITLEMENTS`, `ENABLE_HARDENED_RUNTIME = YES`, Debug `CODE_SIGN_IDENTITY = -` and an empty `DEVELOPMENT_TEAM`. Info.plist has `LSUIElement` = YES and takes its version keys from the build settings.
- [ ] **Step 2: Check the project.** Run `xcodebuild -list -project LastByte.xcodeproj`. Expected: targets `LastByte` and `LastByteTests`, scheme `LastByte`.
- [ ] **Step 3: Write the failing tests.**

```swift
// AppVersionTests.swift
@Test func versionComesFromXcconfig() {
    #expect(AppVersion.marketing == "0.0.1")
    #expect(AppVersion.build == "1")
    #expect(AppVersion.label == "LastByte 0.0.1 (1)")
}
@Test func noDockIcon() {
    #expect(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
}
@Test func bundleID() { #expect(Bundle.main.bundleIdentifier == "app.lastbyte.LastByte") }

// LocalizationTests.swift. Helper: the app bundle's pl.lproj as a Bundle.
@Test func quitIsPolish() {
    #expect(polish.localizedString(forKey: "Quit LastByte", value: nil, table: nil) == "Zakończ LastByte")
}
```

- [ ] **Step 4: Run the tests and watch them fail.** Run `xcodebuild test -scheme LastByte -destination 'platform=macOS' -derivedDataPath build/DerivedData`. Expected: build failure, because `AppVersion` isn't defined.
- [ ] **Step 5: Implement.**
  - `AppVersion` reads `CFBundleShortVersionString` and `CFBundleVersion` from `Bundle.main`.
  - `LastByteApp` is `@main`, with `MenuBarExtra("LastByte", systemImage: "arrow.up.arrow.down.circle") { MenuContent() }` and `.menuBarExtraStyle(.menu)`.
  - `MenuContent` shows `Text(AppVersion.label)` (disabled), a `Divider`, and `Button("Quit LastByte")`, which calls `NSApplication.shared.terminate(nil)`.
  - The String Catalog's development language is English, with a Polish translation.
  - If Debug can't launch under ad-hoc signing with Hardened Runtime, turn Hardened Runtime off for Debug only.
- [ ] **Step 6: Run the tests and watch them pass.** Same command as step 4. Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 7: Launch check.** Run `open build/DerivedData/Build/Products/Debug/LastByte.app`. Then `lsappinfo info -only ApplicationType "LastByte"` prints `UIElement`.
- [ ] **Step 8: Commit.** `git commit -m "Add the LastByte menu bar app skeleton"`

### Task 2: Sparkle updates, asking before the first check

**Files:**
- Modify: `LastByte.xcodeproj` (package dependency `Sparkle`, product `Sparkle` linked into `LastByte`), commit `LastByte.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`
- Create: `LastByte/Updater.swift`
- Modify: `LastByte/LastByteApp.swift`, `LastByte/MenuContent.swift`, `LastByte/Info.plist`, `LastByte/Localizable.xcstrings`
- Create: `LastByteTests/UpdaterConfigurationTests.swift`
- Modify: `LastByteTests/LocalizationTests.swift`

**Interfaces:**
- Consumes: `MenuContent` from Task 1.
- Produces: `@MainActor final class Updater: ObservableObject`, which owns `SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)` and has `@Published private(set) var canCheckForUpdates: Bool` and `func checkForUpdates()`.
- Produces: `struct CheckForUpdatesButton: View`, with `init(updater: Updater)`.
- Produces: Sparkle's tools at `build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/`. Confirm the path after the package resolves, and record it in Task 4.

- [ ] **Step 1: Write the failing tests.**

```swift
// Helper: info(_ key: String) -> Any? returns Bundle.main.object(forInfoDictionaryKey: key).
@Test func feedIsOnOwnDomain() {
    #expect(info("SUFeedURL") as? String == "https://lastbyte.app/appcast.xml")
}
@Test func asksBeforeFirstCheck() { #expect(info("SUEnableAutomaticChecks") == nil) }
@Test func noSystemProfile() { #expect(info("SUEnableSystemProfiling") as? Bool == false) }
@Test func publicKeyIsEd25519() {
    let key = try #require(info("SUPublicEDKey") as? String)
    #expect(Data(base64Encoded: key)?.count == 32)
}
// LocalizationTests.swift
@Test func checkForUpdatesIsPolish() {
    #expect(polish.localizedString(forKey: "Check for Updates…", value: nil, table: nil) == "Sprawdź aktualizacje…")
}
```

- [ ] **Step 2: Run the tests and watch them fail.** Use the command from Task 1, step 4. Expected: these five fail, and the others pass.
- [ ] **Step 3: Add the package.** Sparkle, from 2.10.1 up to the next major. Run `xcodebuild -resolvePackageDependencies -derivedDataPath build/DerivedData`. Expected: `Package.resolved` lists Sparkle 2.10.1.
- [ ] **Step 4: Generate the EdDSA key.** Run `build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys`. It stores the private key in the login Keychain and prints the public key. If it shows a Keychain prompt or hangs, stop. Leave this step for the human, and use a clearly marked placeholder key until they run it. Put the public key in `SUPublicEDKey`.
- [ ] **Step 5: Implement.**
  - `Updater` follows Sparkle's documented SwiftUI pattern: `canCheckForUpdates` follows `updater.publisher(for: \.canCheckForUpdates)`.
  - `LastByteApp` creates one `Updater` as `@StateObject`.
  - `MenuContent` gets `CheckForUpdatesButton` between the version label and the divider.
  - Add the Info.plist keys from Global Constraints, plus the Polish string „Sprawdź aktualizacje…”.
- [ ] **Step 6: Run the tests and watch them pass.** Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 7: Commit.** `git commit -m "Add Sparkle updates that ask before the first check"`

### Task 3: Release library with tested preflight and appcast logic

**Files:**
- Create: `scripts/release-lib.sh` (functions only, no side effects when sourced)
- Create: `scripts/tests/release-lib.test.sh`, plus fixtures in `scripts/tests/fixtures/` (an appcast with two items) and stub commands in `scripts/tests/stubs/`

**Interfaces** (all bash functions; they return non-zero and print `release: <reason>` to stderr on failure):
- `max_appcast_build <appcast>` prints the highest `<sparkle:version>`, or `0` when the file is missing.
- `preflight_release <version> <build> <notes_dir> <site_repo>` runs every check from the spec's Release script step 1. It also checks that `<site_repo>/site/index.html` exists, and that `gh release view v<version>` fails, which catches drafts.
- `preflight_local <version> <notes_dir>` only checks that the notes exist.
- `release_mode [--local]` prints `release` or `local`.
- `appcast_item <version> <build> <url> <length> <ed_signature> <notes_dir>` prints one `<item>` with the `title`, `pubDate` (RFC 822), `sparkle:version`, `sparkle:shortVersionString`, `sparkle:minimumSystemVersion` 15.0, `description` and `enclosure` elements.
- `insert_appcast_item <appcast> <item_file>` creates the appcast with an empty channel when missing, then inserts the item before the first `<item>`, or before `</channel>` when there's none.
- Release notes are `release-notes/<version>.en.html` and `release-notes/<version>.pl.html`. This refines the spec's single `<version>.html`. Check whether Sparkle 2.10.1 picks `<description xml:lang>` by language. If it does, emit one description per language. If it doesn't, emit one description with Polish first, then English.

- [ ] **Step 1: Write the failing tests.** The test runner is plain bash with `assert_eq` and `assert_fails`, and each case runs in a fresh `mktemp -d` git repo. Cases:
  - `max_appcast_build` gives `0` for a missing file and `7` for the fixture.
  - `insert_appcast_item` on a missing file makes a parseable feed with one item (`xmllint --noout`). On the fixture, the new item comes first and the two earlier items are unchanged (`diff` of the extracted items).
  - `preflight_release` fails on: a dirty tree, a branch other than `main`, an existing tag, an existing GitHub release (stub `gh` that exits 0), build ≤ 7 against the fixture, missing notes, an empty site repo, and a site repo without `site/index.html`. It passes on a clean repo on `main` with a stub `gh` that exits 1.
  - `release_mode` prints `local` with no identity (stub `security`), `local` with an identity but a failing notary check (stub `xcrun`), `release` when both succeed, and `local` with `--local` even when both succeed.
- [ ] **Step 2: Run the tests and watch them fail.** Run `scripts/tests/release-lib.test.sh`. Expected: every case fails, because `release-lib.sh` doesn't exist yet.
- [ ] **Step 3: Implement the functions** in `scripts/release-lib.sh`, matching the signatures above. Parse XML with `xmllint --xpath`. Insert the item with `awk`.
- [ ] **Step 4: Run the tests and watch them pass.** Expected: every case passes, and the script exits 0.
- [ ] **Step 5: Commit.** `git commit -m "Add the release library with preflight and appcast tests"`

### Task 4: Release script

**Files:**
- Create: `scripts/release.sh`, `scripts/ExportOptions.plist` (`method` = `developer-id`, `signingStyle` = `manual`)
- Create: `release-notes/0.0.1.en.html`, `release-notes/0.0.1.pl.html` (one line each: the first skeleton build, for testing updates)

**Interfaces:**
- Consumes: every function from Task 3. Sparkle's `sign_update` path from Task 2.
- Usage: `LASTBYTE_SITE_REPO=<path> scripts/release.sh [--local]`.

- [ ] **Step 1: Write `release.sh`.** It follows spec steps 1–9 in order and reads the version and build from `xcodebuild -showBuildSettings`.
  - Local mode archives with `CODE_SIGN_IDENTITY=-`, so Xcode signs Sparkle's parts inside-out. It then copies the `.app` out of the archive.
  - Release mode exports with `ExportOptions.plist`, then notarizes, staples and runs `spctl`.
  - The zip goes to `build/release/LastByte-<version>.zip`, or `LastByte-<version>-local.zip` in local mode.
  - Release mode signs the zip with `sign_update`. It writes the item to a temp file and calls `insert_appcast_item` on `$LASTBYTE_SITE_REPO/site/appcast.xml`.
  - It runs `gh release create v<version> --draft --repo macprzepiora/lastbyte`, with the zip and the English notes.
  - Last, it prints the publish order from the spec's step 9.
- [ ] **Step 2: Run it in local mode.** Run `scripts/release.sh --local`. Expected:
  - `build/release/LastByte-0.0.1-local.zip` exists.
  - `codesign --verify --deep --strict` on the unzipped app passes.
  - The output ends with what's missing for release mode, and neither the site repo nor GitHub was touched.
- [ ] **Step 3: Check the release-mode guard.** Run `scripts/release.sh` with no `--local`. On this Mac it has no identity yet, so it must pick local mode and say so.
- [ ] **Step 4: Commit.** `git commit -m "Add the release script"`

### Task 5: Move the app's docs into this repo

**Files** (sources are in the website's repo):
- Create: `GLOSSARY.md` (Directions, Sync state, Polish UI terms with the Polish copy conventions, Product, Distribution, User)
- Create: `docs/spikes/README.md`, `docs/spikes/001-icloud-upload-observability.md`, `docs/spikes/002-icloud-download-observability.md`
- Create: `spikes/001-icloud-upload-observability/`, `spikes/002-icloud-download-observability/` (tracked files only, no `.build/` or `build/`)
- Create: `docs/adr/0001-update-feed-on-own-domain.md` (the feed URL and the ask-first rule, with the reasons from the spec)
- Create: `AGENTS.md`, `docs/agents/issue-tracker.md`, `docs/agents/triage-labels.md`, `docs/agents/domain.md`
- Modify: `README.md` (the two approved wordings from the spec's README section)

- [ ] **Step 1: Copy the files.** Copy the spike reports, spike code and agent docs. Fix their links so they point within this repo, or at `https://lastbyte.app` for site pages.
- [ ] **Step 2: Write the rest.** Write `GLOSSARY.md` and the ADR. Before writing `AGENTS.md`, invoke `mattpocock-skills:writing-for-agents`. `AGENTS.md` covers:
  - what the repo is,
  - the build, test and release commands from Tasks 1, 3 and 4,
  - the glossary and ADR pointers,
  - the public-repo rule from Global Constraints.
- [ ] **Step 3: Update the README** with the two approved wordings.
- [ ] **Step 4: Check for personal details.** Run `git grep -n -I -E '/Users/|mac\.przepiora|@[a-z0-9-]+\.[a-z]{2,}|maciej' -- . ':!LICENSE'`. Expected: no matches, apart from `hello@lastbyte.app` if a doc names it.
- [ ] **Step 5: Check the links.** Every relative Markdown link points at a file that exists. A one-line loop over `grep -o '](\([^)#]*\)'` is enough.
- [ ] **Step 6: Commit.** `git commit -m "Move the glossary, spikes and agent docs into the app repo"`

### Task 6: Website repo branch and final verification

**Files** (website repo, new branch `app-skeleton`):
- Create: `site/appcast.xml` (empty channel, the same shape `insert_appcast_item` creates)
- Modify: `GLOSSARY.md` (keep Business, link to the app repo for the rest)
- Delete: `docs/spikes/`, `spikes/`
- Modify: `docs/decision.md` (Distribution → Trust: the new README wording, and links to the moved spikes), `docs/status.md`

- [ ] **Step 1: Make the website repo changes** and run `xmllint --noout site/appcast.xml`. Expected: no output.
- [ ] **Step 2: Run the spec's verification list in the app repo.**
  - `xcodebuild test` passes.
  - Run `scripts/tests/release-lib.test.sh` and `scripts/release.sh --local`, as in Task 4, step 2.
  - Launch with `-AppleLanguages "(pl)"`. The menu shows the Polish labels, and „Sprawdź aktualizacje…” opens Sparkle's window. Until the empty feed is live, a feed error there is expected. This check is visual, so it's done by the human or through computer use. Note which.
  - Run `nettop -p <pid> -L 1` every 10 s for 2 minutes after the first launch, with a fresh defaults domain (`defaults delete app.lastbyte.LastByte` first). Expected: no TCP connections.
  - `git log -p | grep -i -E 'BEGIN .*PRIVATE|app-specific|notarytool store'` finds no secrets.
- [ ] **Step 3: Update `docs/status.md`** in the website repo. List what works, the human's steps from the spec's one-time setup table (back up the EdDSA key, and after enrollment the certificate and the notary profile), and what's left: the post-enrollment update-loop test.
- [ ] **Step 4: Commit** each repo on its branch. Push nothing.
