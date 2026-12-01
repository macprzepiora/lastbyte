# Glossary

The terms LastByte's code, UI copy, issues and docs share. Use them exactly as defined.

Define terms by what the user is waiting for, never by the API that reports it. "Pending item" was once defined by an upload-only API key, and the whole design narrowed to uploads without anyone deciding it.

## Directions

- **Upload**: an iCloud Drive transfer from this Mac to iCloud. Until it finishes, the only copy of the file is on this Mac, so an upload is about keeping data safe.
- **Download**: an iCloud Drive transfer from iCloud to this Mac. The file is already safe in iCloud, so a download is about having the file here.
  - _Avoid_: "download" for getting the LastByte app. Say **install**.
- **Direction**: whether a transfer is an upload or a download. Every state, count, ETA and Done belongs to one direction.
  - _Avoid_: "sync" when only one direction is meant.
- **Migration**: a one-off event that makes iCloud Drive move far more data than usual, such as moving to a new Mac, turning on Desktop & Documents, or freeing disk space. Each moment in a migration has one direction: moving to a new Mac is an upload on the old Mac, then a download on the new one.

## Sync state

- **Pending upload**: a file under a watched root that iCloud hasn't yet reported as uploaded.
- **Pending download**: a file under a watched root that iCloud reports as downloading or queued to download.
- **Pending item**: a pending upload or a pending download.
  - _Avoid_: "waiting" for pending items ("1,204 files waiting to upload"), because **Waiting** is a state. Say "1,204 files to upload".
- **Cloud-only**: a file whose contents are in iCloud but not on this Mac. With Optimize Mac Storage on, this is a normal resting state. A cloud-only file is not a pending download unless iCloud reports it downloading or queued.
  - _Avoid_: "evicted", "dataless", "placeholder" in copy.
- **Bytes remaining**: for one direction, the total size of its pending items, minus the bytes iCloud reports already transferred for files in flight.
- **ETA**: bytes remaining divided by the smoothed rate at which bytes remaining decreases. One per direction. It is always shown as a range, never as a single number.
- **Stalled**: a direction has pending items, but its bytes remaining hasn't decreased for 3 minutes.
- **Waiting**: a direction has pending items, but iCloud isn't transferring any of them.
- **Idle**: a direction has no pending items. Copy names the direction ("Nothing to upload"), never a bare "idle".
- **Done**: a direction's pending items have all finished.
  - Uploads: "iCloud reports everything uploaded". Never "confirmed by server", which the app can't observe.
  - Downloads: "iCloud reports everything downloaded". Never "all files are on this Mac": the app can't tell whether iCloud has listed every file yet.
  - A bare "Done" appears only when both directions are done.
  - _Avoid_: "really done", "synced", "complete".

### Polish UI terms

| English | Polish |
|---|---|
| upload (noun) / to upload / uploaded | wysyłanie / wysłać / wysłane |
| download (noun) / to download / downloaded | pobieranie / pobrać / pobrane |
| Uploading | Wysyłanie |
| Downloading | Pobieranie |
| Waiting | Czekanie |
| Stalled | Zatrzymane |
| Nothing to upload / Nothing to download | Nic do wysłania / Nic do pobrania |
| 1,204 files to upload / to download | 1204 pliki do wysłania / do pobrania |
| Cloud-only | Tylko w iCloud |
| Done (uploads) | Gotowe ("iCloud zgłasza wysłanie wszystkich plików") |
| Done (downloads) | Gotowe ("iCloud zgłasza pobranie wszystkich plików") |
| Keep Mac awake until done | Nie usypiaj Maca do końca |
| Support LastByte | Wesprzyj LastByte |
| Install (the app) | Zainstalować (aplikację) |
| Release / the first release | Wydanie / pierwsze wydanie |

Polish copy uses 24-hour time, decimal commas (`38,2 GB`), Polish quotation marks („…”) and prices in zł with VAT included. Avoid gendered past-tense forms when addressing the reader.

## Product

- **Keep-awake**: blocking *idle* system sleep with an IOPM assertion while there are pending items in either direction. It can't stop the Mac sleeping when the lid closes, and it doesn't try to.
- **Observe only**: LastByte reads transfer state. It never starts or stops a transfer, never evicts a file, and never triggers a download by reading a cloud-only file.

## Distribution

- **Release**: a published, notarized build of LastByte. People install a release, and LastByte updates itself to newer ones.
  - _Avoid_: "download" or "direct download" for a release, which collide with **download**. Avoid "direct sale", "Pro", "buy" and "price": LastByte is free and open source.
- **Install**: getting a release onto a Mac. It's the only verb copy uses for getting the app.
- **Support**: money a user gives voluntarily to thank the author. Nothing is unlocked by it. Copy says "Support LastByte" („Wesprzyj LastByte”).
  - _Avoid_: "donate" and "darowizna", which in Polish names a tax category. Also avoid "tip", "sponsor" and "buy me a coffee" in LastByte's own copy.

## User

- **User**: the person LastByte is for, a non-technical Mac user in the middle of a migration. Developers who contribute to LastByte are contributors, not users.
  - _Avoid_: "buyer", "customer". Nothing is sold.
