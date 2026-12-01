# 001: iCloud upload observability

> Written on 2026-11-19, before LastByte became free and open source (2026-11-21). The kill rules, the Pro tier and the dated gates it mentions no longer apply. The technical findings stand.

| | |
|---|---|
| Status | done |
| Timebox | 8 h |
| Dates | started 2026-11-19, finished 2026-11-19 |
| Code | `spikes/001-icloud-upload-observability/` |
| Feeds | the project's decision record → kill rule K4, the v1 ETA design, and the Mac App Store as a v2 option |

## Question

Do iCloud Drive uploads publish per-file byte progress that an app can observe, unsandboxed and sandboxed? And can an app read upload state at all?

## How results change the plan

| Result | Meaning |
|---|---|
| Unsandboxed: byte progress arrives | v1's ETA is built on `Progress` |
| Unsandboxed: no bytes, but upload state readable | Keep-awake becomes the main feature, with a coarse file-size ETA as secondary |
| Unsandboxed: upload state unreadable | **K4: kill** |
| Sandboxed: bytes arrive and access holds for 1 h | The Mac App Store is a real v2 candidate |
| Sandboxed: anything else | The App Store stays closed |

## Procedure

Build the two apps (from the code folder):

```sh
cd spikes/001-icloud-upload-observability && ./build.sh
```

Each run uploads 2 GB of random data to iCloud Drive.

### Run A: unsandboxed (menu bar icon Ⓤ)

1. `open build/LastByteSpike-unsandboxed.app`
2. Ⓤ → **Use default iCloud Drive folder** → **Start probes**. Allow access if macOS asks, and note that it asked.
3. Ⓤ → **Keep Mac awake**, then check with `pmset -g assertions | grep -i lastbyte`.
4. `./make-test-file.sh`
5. When Ⓤ shows "Pending 0 file(s)", choose **Stop probes**.

### Run B: sandboxed (menu bar icon Ⓢ)

1. `open build/LastByteSpike-sandboxed.app`
2. Ⓢ → **Choose iCloud Drive folder…** → pick iCloud Drive → **Start probes**.
3. Quit Ⓢ, open it again and **Start probes**. This tests whether the saved bookmark survives a relaunch.
4. Ⓢ → **Keep Mac awake**, then check with `pmset` as in run A.
5. `./make-test-file.sh`
6. Leave Ⓢ running for at least 1 hour, to check for access lost mid-session (FB22547671).
7. After the hour, upload three 256 MB files at once:

   ```sh
   for f in a b c; do ./make-test-file.sh "multi-$f.bin" 256 & done; wait
   ```

   This checks that `Progress` still arrives after an hour, not just that the folder stays readable. It also answers what run A couldn't: does each file publish its own `Progress`?
   - Three `PUBLISHED` lines with `total=268435456`: per file.
   - One line with `total=805306368`: aggregated.
   - None, while `[poll]` shows the files pending: progress access was lost.
8. **Stop probes**.

### Logs

| Variant | Log file |
|---|---|
| Unsandboxed | `~/Library/Logs/LastByteSpike/unsandboxed.log` |
| Sandboxed | `~/Library/Containers/app.lastbyte.spike.sandboxed/Data/Library/Logs/LastByteSpike/sandboxed.log` |

| Log line | Answers |
|---|---|
| `[progress] PUBLISHED … completed=… total=…` | Byte progress, and through `sub=`, which subscription fired |
| `[poll] … pending= … bytesRemaining= … rate=` | Upload state, size, and the file-size ETA |
| `[access] … bookmark resolved / folder readable changed to false` | Sandbox access, survival across a relaunch, loss after an hour |
| `[power] IOPMAssertionCreateWithName result=0` | Keep-awake |

### Clean up

Delete `iCloud Drive/LastByteSpike/` (about 4 GB) and quit both apps.

## Results

| # | Probe | Unsandboxed | Sandboxed |
|---|---|---|---|
| 1 | App launches and detects its sandbox | ✅ | ✅ |
| 2 | Power state readable (Low Power Mode, AC or battery) | ✅ AC Power | ✅ AC Power |
| 3 | Keep-awake assertion created and visible in `pmset` | ✅ | ✅ |
| 4 | iCloud Drive folder readable | ✅ 139 entries | ✅ 140 entries |
| 5 | Bookmark survives a relaunch | n/a | ✅ `stale=false` |
| 6 | `Progress` published for the upload, with byte counts | ✅ exact bytes, smooth, but `fileURL` is nil | ✅ Same as unsandboxed |
| 7 | Subscription on the *parent* folder fires for a grandchild file | ❌ as expected: one folder level only | ❌ Same |
| 8 | `isUploaded`, `isUploading` and size readable; file-size ETA works | ✅ state readable. ⚠️ False `uploadingError`; file-size ETA is a single step | ✅ ⚠️ Same |
| 9 | FSEvents fire during the upload | ⚠️ On arrival and on completion only | ⚠️ Same |
| 10 | Access still there after 1 h (FB22547671) | n/a | ✅ Readable, and new uploads still publish `Progress` |
| 11 | TCC prompts seen | ✅ One, for iCloud Drive access, on the first folder listing. Accepted. | ✅ None. The folder picker is the only grant. |

Probes 1–2 were confirmed on 2026-11-19 (macOS 27.2.1, Apple silicon).

### Run A details (2026-11-19, 09:20–09:25 CET)

One 2 GiB file (`spike-092124.bin`), with probes on the iCloud Drive root and on `LastByteSpike/`.

- **Progress (6).** One `Progress` was published 4 s after the file landed: `kind=file`, `total=2147483648`. `completed` rose steadily to the total over 192 s (about 11 MB/s), and the `Progress` was unpublished when the upload finished.
  - `fileURL` and `fileOperationKind` were both nil, so the `Progress` doesn't say which file it belongs to.
  - The fix is not to attribute at all: bytes remaining = Σ `fileSize` of pending files − Σ `completed` of the published progresses. This holds as long as each in-flight file publishes its own `Progress` (checked in run B, step 7).
- **One level (7).** Only the subscription on `LastByteSpike/` fired, never the one on the root. This confirms the decision doc: subscribe per folder.
- **Upload state (8).**
  - `isUploading` was false on the first poll, then true until the upload finished, after which `isUploaded` was true.
  - `uploadingError` stayed set for the *whole healthy upload* ("Couldn't access your iCloud account…") and cleared when it finished. v1 must not show this as a failure while bytes are moving.
  - The file-size ETA can't see inside a file: bytes remaining stayed at 2 GiB for 3 minutes, then dropped to 0. It's only useful with many files.
- **FSEvents (9).** 3 events when the file arrived, 2 when it finished, none in between. Good enough to trigger a re-scan, but no use as a progress signal.
- **Keep-awake (3).** `IOPMAssertionCreateWithName` returned 0, and `pmset -g assertions` listed `PreventUserIdleSystemSleep named: "LastByte spike: upload in progress"` for the app's process.
- **Folder access (4, 11).** macOS showed a TCC prompt asking to let the app access the iCloud Drive folder. It appeared on the first listing of the root, which blocked for 7 s (09:20:31 → 09:20:38) until the prompt was accepted. v1's onboarding has to cover this prompt.

### Run B details (2026-11-19, from 09:50 CET)

Same setup as run A: the folder was chosen in the open panel, then Ⓢ was quit and reopened before **Start probes**. One new 2 GiB file (`spike-095109.bin`).

- **Bookmark (5).** After the relaunch: `bookmark resolved … stale=false`, `startAccessingSecurityScopedResource=true`, folder readable with 140 entries. No TCC prompt beyond the open panel (11).
- **Progress (6, 7).** Behaved exactly as in run A, from inside the sandbox with a read-only, user-selected grant.
  - One `Progress` with `total=2147483648` was published 2 s after the file appeared. It was unpublished at 100% after 228 s (about 9.4 MB/s), with 45 logged updates in between.
  - `fileURL` was nil again, and only the `LastByteSpike/` subscription fired.
- **Upload state (8).** Same as run A: `isUploading` true, `uploadingError` set for the whole healthy upload, then `isUploaded` true. The file-size ETA is again a single 2 GiB → 0 step.
- **FSEvents (9).** Same as run A: 3 events on arrival, 2 on completion.
- **Keep-awake (3).** `result=0`, and `pmset` listed `PreventUserIdleSystemSleep named: "LastByte spike: upload in progress"` for Ⓢ's process. An hour later it was still held (`01:00:00`).
- **After 1 h (10), step 7.** Probes ran from 09:50:22. The folder was readable on every 5-second poll, and there was never a `readable changed to false` line. At 10:51, three 256 MB files were uploaded at once:
  - **Per-file progress.** Three separate `PUBLISHED` lines appeared, each with `total=268435456`. Each file publishes its own `Progress`, so the bytes-remaining sum from run A holds.
  - **Two at a time.** Two progresses were published at once (10:51:13) and finished together (10:52:37). The third was published 30 s after the others, while `[poll]` already reported all three as `uploading=true`, and it finished at 10:52:46.
    - So `isUploading` can mean "queued", not "bytes moving". A queued file counts at its full size until its `Progress` appears, which the bytes-remaining sum already handles.
  - All three were done in 94 s (about 8.6 MB/s).

## Verdict

- **Unsandboxed: byte progress arrives.** v1's ETA is built on `Progress`. K4 doesn't fire.
- **Sandboxed: bytes arrive and access holds for 1 h.** The Mac App Store is a real v2 candidate.
  - The hour didn't include sleep and wake, an iCloud sign-out, or App Store signing (this build was ad-hoc). Before committing to an App Store build, rerun run B under those conditions.

What this changes in the v1 design (the project's decision record → v1 scope):

1. **Bytes remaining** = Σ `fileSize` of pending files − Σ `completedUnitCount` of the live progresses. No attribution is needed, which matters because the published `Progress` has a nil `fileURL`.
2. **Subscribe to every folder** that has pending files. A subscription only covers that folder's direct children.
3. **Ignore `uploadingError`** while bytes are moving. It was set for every healthy upload in both runs.
4. **"Uploading" isn't "moving".** iCloud ran two uploads at a time. A file reported as uploading may be queued with no `Progress` yet.
5. **FSEvents are triggers, not progress.** They fire when a file arrives and when it finishes, never during the upload.
6. **Onboarding:** the unsandboxed app gets one TCC prompt for iCloud Drive access, on its first read of the folder.

## Notes

- Both apps are signed ad-hoc. Security-scoped bookmarks may not survive a *rebuild*, because the signature changes. Relaunching without rebuilding is the valid test.
- Ad-hoc signing is enough to create a security-scoped bookmark. The first attempt in run B failed with `bookmark save FAILED: … "Failed to retrieve app-scope key"` (Code 256). That instance had been launched from `spike/build/`, and the folder was moved to `spikes/001-…/build/` while it ran. The same binary, launched from the new path, saved the bookmark. If you move a running app's bundle, relaunch it before making bookmarks.
- The sandboxed app has only read-only access to the folder you pick, so it can't create the test folder. Run A, or `make-test-file.sh`, creates it.
