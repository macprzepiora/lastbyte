# 002: iCloud download observability

> Written on 2026-11-19, before LastByte became free and open source (2026-11-21). The kill rules, the Pro tier and the dated gates it mentions no longer apply. The technical findings stand.

| | |
|---|---|
| Status | done |
| Timebox | 5 h (what's left of the 8 h spike budget after spike 001) |
| Dates | started 2026-11-19, finished 2026-11-19 (verdict was due 2026-11-24) |
| Code | `spikes/002-icloud-download-observability/` |
| Feeds | the project's decision record → Directions (how much of downloads v1 gets), and the landing copy change before K1 opens on 2026-11-25 |

## Question

Can an unsandboxed app see which iCloud Drive files are pending download and how many bytes are left, without triggering downloads itself?

Only unsandboxed: v1 is a direct sale, so the sandbox doesn't matter until v2.

## How results change the plan

"Pending download" means a file iCloud reports as downloading or queued to download. A cloud-only file that nobody asked for doesn't count (`GLOSSARY.md`).

| Result | Meaning |
|---|---|
| Download state readable, bytes arrive (per-file `Progress` or a system-wide total), **and** queued files are visible before their bytes move | **Ceiling.** Downloads get the same Pro features as uploads: bytes remaining, ETA, keep-awake and a Done notification. The copy promises "how long" for both directions. About 8 h of v1. |
| Download state readable, but there's no trustworthy total: no bytes, or queued files only show up once they start | **Floor.** Free shows "Downloading N files". Pro keeps the Mac awake until downloads are done and notifies. There's no download ETA, because one that only counts started files would mislead. The copy promises the state and keep-awake, not "how long". About 4 h of v1. |
| Download state unreadable: nothing changes while Finder's Download Now runs | Downloads leave v1 and the roadmap (no kill: they're additive). The copy stays upload-only. |
| A scan with the TN3150 opt-out still downloads a cloud-only file | v1's scanner must skip cloud-only folders and can't count what's inside them. That's a January design change for uploads too, not a kill. The download level still comes from the rows above. |
| No verdict by 2026-11-24 | The K1 copy stays upload-only for the whole window. Downloads' v1 level is decided at the 2026-12-31 gate. |

## Procedure

Written 2026-11-19, before any code or run. One Mac: macOS 27.2.1, Apple silicon, Optimize Mac Storage left as it is.

### The probe app

`spikes/002-icloud-download-observability/` starts from spike 001's app, with only the unsandboxed variant kept. Spike code may build on spike code, but v1 still starts clean. Menu bar icon Ⓓ.

```sh
cd spikes/002-icloud-download-observability
./build.sh             # build/LastByteSpike002.app, signed ad-hoc
./make-test-files.sh   # the test files below, about 2 GiB of random data uploaded from this Mac
```

What it does:

- **Opt-out for the whole app.** At launch it calls `setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)` (TN3150), as v1 will. Nothing the app does should download a file, so every download in the runs comes from Finder.
- **Poll, every second,** of every item under `iCloud Drive/LastByteSpike002/`:
  - Download keys: `ubiquitousItemDownloadingStatus`, `IsDownloading`, `DownloadRequested`, `DownloadingError`. Also `IsUploaded`, to know when eviction can start.
  - Sizes: `fileSize`, `totalFileSize`, `fileAllocatedSize`, and from `lstat` the blocks on disk and the `SF_DATALESS` flag (TN3150's test for cloud-only).
  - A `[file]` line whenever any of these change for an item, and a `[poll]` summary every second.
- **`Progress` subscriptions** on `~/Library/Mobile Documents`, the iCloud Drive root, the test folder, `run-a/`, `run-b/` and each test file. A subscription only covers one folder level (spike 001), and a per-file subscription says which file a `Progress` belongs to, even with a nil `fileURL`.
  - Each `Progress` gets an id. It's logged when published, when unpublished, and whenever any field changes (checked every second): `kind`, `fileOperationKind`, `fileURL`, completed and total units, `fileTotalCount`, `fileCompletedCount`, both localized descriptions and the whole `userInfo`. Nayantara says some of these fill in late.
- **FSEvents** on the iCloud Drive root, logging test-folder events with their flags. v1 re-checks files when FSEvents fire, so it needs to know whether a download request fires one.
- **Menu items:**
  - **Evict test files:** `evictUbiquitousItem` on every file in the test folder, logging each error.
  - **Scan test folder (opt-out):** on its own thread, sets the opt-out again for that thread, then does what v1's scanner does: enumerates with resource keys and `lstat`s every item. Then it tries to read 1 byte of `scan-probe.bin`. A metadata scan might not download anything even without the opt-out, so only the read shows the opt-out blocking a download. Five seconds later it `lstat`s everything again and logs whether every item that was cloud-only still is.
  - **Evict run-a folder:** `evictUbiquitousItem` on the folder itself, for the cloud-only folder test.

| Test file | Size | For |
|---|---|---|
| `run-a/a-1gib.bin` | 1 GiB | run A |
| `run-b/b-01.bin` … `b-20.bin` | 20 × 50 MiB | run B |
| `scan-probe.bin` | 50 MiB | the scan's 1-byte read |

### Steps

The human does the steps marked **Finder**. The agent reads `~/Library/Logs/LastByteSpike002/probe.log` after each step and asks for the next one.

**Setup**

1. `./make-test-files.sh`, then `open build/LastByteSpike002.app` → Ⓓ → **Start probes**. Note any TCC prompt.
2. Wait for `[poll]` to show `uploaded=22/22`, about 4 minutes at spike 001's upload rate.
3. Ⓓ → **Evict test files**. It worked when every file shows `status=notDownloaded dataless=true`, with `fileSize` unchanged.
   - If eviction is refused: delete the folder, run `./make-test-files.sh ~/LastByteSpike002-upload`, and upload that folder at icloud.com → iCloud Drive. Files that arrive from outside the Mac stay cloud-only here. Never toggle Optimize Mac Storage: turning it on can evict real files, and turning it off downloads all of them.

**Scan (TN3150)**

4. Ⓓ → **Scan test folder (opt-out)**. It passes when `[scan] RESULT` says every cloud-only item still is, the read fails with an error instead of returning a byte, and no `[file]` line follows in the next 30 seconds.

**Run A: one file, the new-Mac mechanism**

5. Wait 30 seconds for a quiet baseline: no `[file]` lines and no `Progress` published.
6. **Finder:** iCloud Drive → `LastByteSpike002` → `run-a` → right-click `a-1gib.bin` → **Download Now**.
7. Wait until `a-1gib.bin` shows `status=current`.

**Run B: many files, the before-a-trip mechanism**

8. **Finder:** right-click the `run-b` folder → **Download Now**.
9. Wait until all 20 files show `status=current`.
10. Ⓓ → **Evict test files**, and wait until all 20 are cloud-only again.
11. **Finder:** right-click `run-b` → **Keep Downloaded**.
12. Wait until all 20 files show `status=current`.

**Cloud-only folder**

13. Ⓓ → **Stop probes**, so the scan is the only thing reading the folder. Then Ⓓ → **Evict run-a folder**. It worked if `[evict]` reports `run-a` with `dataless=true`. If the folder never becomes cloud-only, the test is inconclusive: public API can't make one.
14. Ⓓ → **Scan test folder (opt-out)**. The `[scan] dir run-a` lines show whether the listing succeeded, failed, or downloaded the folder.

**Clean up**

15. Quit Ⓓ, and delete `iCloud Drive/LastByteSpike002/`. Keep Downloaded goes with the folder.

### Logs

| Log line | Answers |
|---|---|
| `[policy] process opt-out … result=0` | The opt-out is on for the whole app |
| `[evict] NAME OK / FAILED: …` | Whether eviction works with Optimize Mac Storage left as it is |
| `[file] NAME status=… requested=… downloading=… error=… size=… alloc=… dataless=…` | Download state per file, at the moment it changes. Whether a cloud-only file reports its full size on a few KB. |
| `[poll] … requested= downloading= current= … pendingBytes= progressDone= remaining=` | How many files are pending download, and bytes remaining, every second |
| `[progress] PUBLISHED / CHANGED / UNPUBLISHED id=… sub=…` | Per-file bytes (`sub=` a file or its folder), and a system-wide total (`sub=Mobile Documents`) with its file counts and Finder's text |
| `[scan] … RESULT …` and `[scan] read …` | The TN3150 row of the results table, for files and for a cloud-only folder |
| `[fsevents] … flags=…` | Whether a download request fires an FSEvent that v1 could re-check on |

### Which probes pick the verdict row

- **State readable:** in run A, `a-1gib.bin` leaves `notDownloaded` with `requested` or `downloading` true before it turns `current`.
- **Bytes arrive:** a `Progress` with rising completed bytes, either per file or system-wide on `Mobile Documents`.
- **Queued files visible before their bytes move:** in run B, all 20 files show `requested` or `downloading` within a few seconds of the click, while some of them have no `Progress` and no bytes on disk yet. Checked for Download Now and for Keep Downloaded.
- If all three hold, it's the ceiling. With state but no trustworthy total, it's the floor. If nothing changes during Download Now, downloads leave v1.

Out of scope, because the timebox can't hold them:
- A fresh new Mac in a VM. Whether it downloads files up front or leaves them cloud-only stays an open risk, checked in the macOS 15 VM planned for February.
- Turning Optimize Mac Storage off.
- Sleep mid-download, and trees of 100k files.

## Results

All on 2026-11-19, macOS 27.2.1 (26B131), Apple silicon, Optimize Mac Storage on. Downloads ran at about 16–21 MB/s.

| # | Probe | Result |
|---|---|---|
| 1 | Opt-out set for the whole app | ✅ `setiopolicy_np` returned 0, policy `OFF` |
| 2 | TCC prompts seen | ✅ One, on the first read: "“LastByteSpike002” wants to access files managed by “iCloud Drive”". It blocked for 7 s until accepted. |
| 3 | Eviction with Optimize Mac Storage as it is | ✅ 22 of 22 files, about 0.6 s each |
| 4 | A cloud-only file reports its full size on almost nothing on disk | ✅ Full `fileSize`, **0 bytes** allocated (not 3 KB), `status=notDownloaded`, `SF_DATALESS` set |
| 5 | Scan with the opt-out keeps every file cloud-only | ✅ 22 of 22, in both scans |
| 6 | Reading 1 byte with the opt-out | ✅ Blocked: `read` fails at once with `EDEADLK` (errno 11). Nothing downloads. |
| 7 | A cloud-only folder with the opt-out | ✅ Listing fails with `EDEADLK`. Nothing downloads, and the folder stays cloud-only. ⚠️ The app can't see what's inside it. |
| 8 | Download state readable when Download Now starts | ✅ `requested=true downloading=true` within 1.3 s of the click, then `status=current` when done |
| 9 | Per-file byte progress | ✅ One `Progress` per file, with `fileURL` set, updated every second |
| 10 | System-wide total on `~/Library/Mobile Documents` | ✅ "Downloading N items", with bytes and file counts, within 1 s of the click |
| 11 | Queued files visible before their bytes move: Download Now | ✅ All 20 within 1.2 s. The last file's bytes started 42 s after the click. |
| 12 | The same with Keep Downloaded | ✅ All 20 within 1.3 s. The last file's bytes started 42 s after the click. |
| 13 | `downloadingError` during healthy downloads | ✅ Never set. No failure was tested. |
| 14 | Folder-level `Progress` | ❌ Unusable: in run B it moved only when a whole file finished, and in run C it stayed at 0 |
| 15 | On-disk size as a progress signal | ❌ 0 until the file finishes, then the full size at once |
| 16 | FSEvents when a download is requested | ❌ None for Download Now. Keep Downloaded fires one `XattrMod` on the folder. Each file fires one when it finishes. |

### What changed from the procedure

- **Network files.** Run A on an evicted file came from a local cache (Notes), so runs A, B and C were done on fresh files uploaded at icloud.com into `LastByteSpike002/net/`. icloud.com can't upload folders, so the folders were created there and the files uploaded into them (`make-net-files.sh`).
- **Keep Downloaded got its own 20 files** (`net/run-c`). Evicting run B's files again would have put them back in the cache.
- **The cloud-only folder came for free.** Folders created on icloud.com arrive here cloud-only, which is a better test than evicting one.

### Setup and scan (11:08–11:14 UTC)

- **TCC (2).** The prompt appeared on the first listing after **Start probes**. Its wording differs from spike 001's: it names the files "managed by iCloud Drive", not the folder.
- **Eviction (3, 4).** `evictUbiquitousItem` worked on every file, 22 in 13 s. Each file then read `status=notDownloaded`, full `fileSize` and `totalFileSize`, `fileAllocatedSize=0`, 0 blocks and `SF_DATALESS` set. Each eviction fired an FSEvent (`Modified|XattrMod`).
- **Scan (5, 6).** The metadata pass listed 25 items in 0.08 s. Five seconds later, all 22 cloud-only files still were. The 1-byte read of `scan-probe.bin` failed at once with `EDEADLK`, and the file stayed cloud-only. The second scan, at 14:09 after all runs, gave the same results.

### Cloud-only folders (12:23–12:26 UTC)

- **Arrival (7).** The `net` folder created on icloud.com arrived here with `dataless=true` and `status=notDownloaded`. The poll lists the test folder every second under the opt-out. For 59 s, listing `net` failed with `NSCocoaErrorDomain` 256, underlying POSIX 11 (`EDEADLK`), and the folder stayed cloud-only.
- **Becoming a normal folder.** At 12:25:20 `net` stopped being cloud-only on its own, when its three subfolders were created on icloud.com. The probe app didn't do it, and it's unclear whether iCloud or Finder did. The subfolders were cloud-only for another 48 s, and then the same happened to them.
- **Evicting a folder.** `evictUbiquitousItem` on `run-a` returned OK after 8 s and evicted its file, but the folder itself was still not cloud-only 30 s later.

### Run A: one 1 GiB file (13:48 UTC)

Download Now on `net/run-a/a-1gib.bin`. Times are from the moment its `Progress` was published.

- **Per-file progress (9).** At 0.0 s a `Progress` was published to both the file's and its folder's subscriptions: `op=Downloading`, `fileURL` set to the file, `total=1073741824`, `completed=0`. Bytes appeared at 3.0 s and rose every second, with 52 updates. It was unpublished at 54.3 s, at 100%, about 19.8 MB/s overall.
- **System-wide total (10).** At 0.4 s, `Mobile Documents` published "Downloading 1 item", `fileTotal=1`, `total=1073741824`. It tracked the per-file bytes a little behind (14.6 MB against 21.0 MB at 4 s) and finished with `fileCompleted=1`.
- **Keys (8).** `requested=true downloading=true` from 1.0 s, still `notDownloaded`, then `status=current` at 55.0 s. `downloadingError` was never set.
- **Disk (15).** `fileAllocatedSize`, the blocks on disk and `SF_DATALESS` didn't change until the file finished. Then they jumped to 1 GiB at once.
- **FSEvents (16).** None at the click. One at the end (`InodeMetaMod|Modified|ChangeOwner|XattrMod`).

### Run B: 20 × 50 MiB, Download Now on the folder (13:50 UTC)

| Seconds after the click | Queued (`Progress` at 0 bytes) | Bytes moving | Done |
|---|---|---|---|
| 5 | 19 | 1 | 0 |
| 15 | 14 | 5 | 1 |
| 25 | 7 | 9 | 4 |
| 35 | 5 | 8 | 7 |
| 45 | 0 | 8 | 12 |
| 65 | 0 | 0 | 19 (20 at 65.2 s) |

- **Queued files (11).** Within 0.1 s of the click, each of the 20 files published its own `Progress`: 52428800 total, 0 completed. All 20 showed `requested=true downloading=true` at 1.2 s. iCloud then moved up to 10 files at once. The last file's first bytes arrived at 42.3 s, so for 41 s it was a pending download with no bytes moving, and visible as one.
- **System-wide total (10).** At 0.7 s: "Downloading 20 items", 0 of 1048576000 bytes, `fileTotal=20`. `completed` rose every second, and `fileCompleted` counted up (1/20 at 14 s, 11/20 at 42 s, 19/20 at 63 s). All 20 files were done in 65.2 s, about 16 MB/s.
- **Folder progress (14).** A `Progress` for the folder itself ("Downloading 20 files…", `fileURL` = the folder) had the right total, but its `completed` moved only when a whole file finished, and `fileCompleted` stayed at 0.
- **FSEvents (16).** None at the click, then one per file as it finished.

### Run C: 20 × 50 MiB, Keep Downloaded on the folder (14:05 UTC)

- **Queued files (12).** The same as run B. Per-file `Progress` objects at 0.0 s, all 20 `requested=true downloading=true` at 1.3 s, and the last file's first bytes at 42.3 s. iCloud moved up to 8 files at once.
- **System-wide total (10).** "Downloading 20 items", 1048576000 bytes from 0.8 s, to `fileCompleted=20` at 50 s. All 20 files were done in 50.3 s, about 21 MB/s.
- **Folder progress (14).** Right total, but `completed` stayed at 0 for the whole run.
- **FSEvents (16).** One `XattrMod` on the folder at 1 s, which is Finder setting the pin, then one per file as it finished.

## Verdict

**Ceiling.** Download state is readable, bytes arrive both per file and as a system-wide total, and queued files are visible before their bytes move. That held for Download Now on one file and on a folder, and for Keep Downloaded.

The TN3150 row doesn't fire. With the opt-out, a scan never downloaded a file or a folder, and a read failed instead of downloading.

What this changes in the v1 design (the project's decision record → v1 scope):

1. **Pending download** = `ubiquitousItemIsDownloading` or `DownloadRequested` is true, and the status isn't `current`. Both flip within about a second of the request, for queued files too. So "downloading" includes "queued", as `isUploading` does for uploads.
2. **Bytes remaining and ETA for downloads** come from the system-wide `Progress` on `~/Library/Mobile Documents`: `totalUnitCount − completedUnitCount`, with file counts. That's one subscription, with no per-folder subscriptions. The sum of the per-file progresses gives the same number, as a cross-check.
3. **Noticing a download start** also comes from that subscription. It publishes within 1 s of a request anywhere in iCloud Drive. FSEvents don't fire when Download Now is clicked.
4. **Ignore** the folder-level `Progress` and the size on disk. Neither moves while bytes arrive.
5. **The scanner** runs with the opt-out for the whole process. A cloud-only folder can't be listed (`EDEADLK`), so it's skipped and nothing in it gets counted. That's correct for uploads: a file that's only in iCloud has nothing to upload.
6. **Onboarding** covers one TCC prompt, now worded "wants to access files managed by iCloud Drive".

What this doesn't show: a failed or stalled download, downloads that iCloud starts by itself (a new Mac, or Optimize Mac Storage off), sleep mid-download, large trees, and macOS 15. One Mac, 41 network files, at most 1 GiB each.

## Notes

- **Evicted files come back from a local cache.** The first run A downloaded a just-evicted 1 GiB file in about 1.8 s (at least 4.7 Gbit/s), while uploads ran at about 10 MB/s. No update between publish and unpublish was caught. To test real downloads, use files that this Mac never held. That probably also means a user who evicts and re-downloads soon after sees near-instant downloads.
- **There's a system-wide total for uploads too.** While the test files uploaded, `Mobile Documents` published two objects, both with bytes: "Uploading 22 items" from the File Provider, which also has file counts, and "Uploading 22 files…" from CloudDocs. Downloads published only the File Provider one. Spike 001 never subscribed there. It could replace per-folder subscriptions for uploads, which would shrink open risk 3 (scale). Check it in January before relying on it.
- **`fileURL` was set** on every per-file progress here, for uploads and downloads. Spike 001, on the same macOS, saw nil. Don't rely on it either way.
- **The system-wide total counts everything in iCloud Drive.** During the spike, it also showed a 4.4 MB file elsewhere downloading when it was opened or previewed in Finder, and an unrelated 6 MB upload. v1's download count will briefly include files that download because someone opened them. The frame check ruled that trigger out of scope, and showing it is harmless.
- **Time.** 11:56–15:15 CET on 2026-11-19, about 3 h 20 min of wall clock, of which about 1 h 10 min was a pause between the icloud.com upload finishing and run A. Within the 5 h timebox.
- **Clean-up.** `iCloud Drive/LastByteSpike002/` and the local upload copies were deleted at 15:09 CET on 2026-11-19. The Keep Downloaded pin went with the folder. The log stays in `~/Library/Logs/LastByteSpike002/probe.log`.
- Research before the spike (2026-11-19). The tags show the source: [DOC] for Apple documentation, [REP] for forum and GitHub reports.
  - Download state keys are documented [DOC]. A cloud-only file reports its full size while using about 3 KB on disk [REP].
  - SyncGlass sees per-file download bytes on macOS 27 [REP]. Nayantara reports a system-wide total on `Mobile Documents` [REP].
  - On iOS, a failed download can keep `isDownloading` true and never set `downloadingError` [REP]. The Stalled rule would cover it, but it's worth watching.
  - Listing a folder or calling `stat` can download cloud-only files and folders unless the scan opts out (TN3150) [DOC].
  - Finder's Keep Downloaded is an undocumented xattr that third-party apps can't set [REP]. LastByte never reads it.
- Sources:
  - https://developer.apple.com/documentation/technotes/tn3150-getting-ready-for-data-less-files
  - https://developer.apple.com/documentation/foundation/urlubiquitousitemdownloadingstatus
  - https://github.com/alberti42/SyncGlass
  - https://github.com/mrinaliniisin/nayantara_icloud_monitor
  - https://eclecticlight.co/2024/03/11/icloud-drive-in-sonoma-optimise-mac-storage-or-not/
