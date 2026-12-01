# The update feed lives on lastbyte.app, and Sparkle asks before checking

Status: accepted 2026-12-01, decided by the human.

LastByte updates itself through Sparkle. The feed is `https://lastbyte.app/appcast.xml`, served from the website. `SUEnableAutomaticChecks` is absent from `Info.plist`, so Sparkle asks the user before its first automatic check, and `SUEnableSystemProfiling` is NO. Both choices are hard to change once copies are installed.

## Why

- **The feed URL is baked into every installed copy.** It can never change for copies already out there. A domain we own can move to another host without stranding them. A GitHub or other third-party URL could not.
- **No request before the user agrees.** Sparkle's default applies: on the second launch it asks whether to check automatically. Until the user says yes, or picks "Check for Updates…", LastByte sends nothing.
- **The update check is the one network request.** LastByte has no account and no analytics. The README's privacy line says exactly this, so the system profile stays off and the feed request stays plain.

## Consequences

- **Hard to reverse.** Copies installed with this feed URL keep it. The site must keep serving `appcast.xml` at that path.
- The release script writes each new entry into the website's `site/appcast.xml`. It never pushes the website's repo, and the human decides when the site deploys.
