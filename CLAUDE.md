# RelicLens: project guide for Claude

RelicLens is a free, open-source (GPL-3.0) macOS menu-bar app that gives Warframe players on Mac (running the Windows game through CrossOver) the relic and trading tools Windows players get from AlecaFrame and WFInfo. Owner: **Aprexer** (GitHub: `Aprexer/RelicLens`).

Read `docs/HANDOFF.md` first for current state and next steps. `docs/ROADMAP.md` is the plan; `docs/RESEARCH.md` has the findings and sources behind it.

## Non-negotiable rules (fair play)

These are the reason the app is safe to use. Never break them, even if asked to "just try":

1. **Read, never touch.** Only read the screen (ScreenCaptureKit) and Warframe's own `EE.log` text file. No memory reading, no code injection, no hooking, no modifying game files.
2. **No in-game automation.** Never send clicks, keys or input to Warframe. Never automate trades.
3. **No private DE APIs.** Do not reverse-engineer, decompile or call the official Warframe app's private API to pull inventory or account data. It would get every user banned. Inventory comes from reading the in-game Inventory screen instead.
4. **warframe.market actions only with consent.** Changes to a user's listings happen only through their own account, via OAuth (preferred) or a token they paste, stored in the macOS Keychain. Never store or ask for passwords. Listing changes after a sale need the user to confirm until detection is proven reliable.
5. **Light on the game.** Only scan while Warframe is the frontmost app, skip work when the screen hasn't changed, and use a fast low-cost check before any full text read.

## Build and run

- No Xcode project. `build.command` compiles `Sources/*.swift` with `swiftc` (Swift 5 mode, macOS 14 target), assembles `RelicLens.app`, signs it, and launches it. Run `./build.command` or double-click it in Finder. Output goes to `build.log`.
- Signing: the script uses the first "Apple Development" or "Developer ID" identity in the keychain if one exists (keeps the Screen Recording permission across rebuilds). Otherwise it signs ad-hoc with a designated requirement tied to the bundle ID `com.ben.reliclens`.
- **Screen Recording permission:** if the signing identity changes, macOS blocks capture ("TCC denied"). Fix: System Settings → Privacy & Security → Screen & System Audio Recording → remove RelicLens with "–", add it back with "+", relaunch. Last resort: `tccutil reset ScreenCapture com.ben.reliclens`.
- Don't rebuild needlessly while the user is testing; each signing change can mean re-granting permission.
- Debug output of the last scan: `debug/last_scan.png` and `debug/last_scan.txt` next to the app (source builds), or `~/Library/Application Support/RelicLens/debug/` for the downloaded app.
- **Downloadable app:** `package.command` builds a universal (arm64 + x86_64) `dist/RelicLens.app`, `dist/RelicLens.dmg` (drag-to-Applications, for first installs) and `dist/RelicLens.zip` (what the updater downloads); `--upload` attaches both to the GitHub Release matching `Info.plist`. Every release needs both files. Signs ad-hoc (keeps Ben's certificate name/email out of public builds) unless a "Developer ID Application" certificate exists; with one plus `NOTARY_PROFILE`, it also notarizes. Ben has no Developer ID today, so users click Open Anyway once.

## Architecture (Sources/)

| File | What it does |
|---|---|
| `App.swift` | Entry point. Menu bar extra (◆), app delegate, reopen handling (shows the control panel). |
| `ControlPanel.swift` | Floating AlecaFrame-style panel (⌃⌥O): Overlay settings, Relics, Prices, Last scan, About tabs. Sits above fullscreen games. |
| `Engine.swift` | Settings (UserDefaults), `LogWatcher` (tails EE.log), `Hotkey` (Carbon: ⌃⌥R scan, ⌃⌥O panel), `LiveScanner` (auto relic labels), manual/auto `scan()`, `Debug.save`. |
| `Capture.swift` | ScreenCaptureKit screenshot of the window titled "Warframe" (falls back to main display unless `windowOnly`). |
| `Recognition.swift` | Apple Vision OCR (`fast`/`accurate`, downscaling, band crop), `Matcher` (fuzzy reward-name matching, Levenshtein), `RelicMatcher` (parses "Lith K12 Relic", fixes OCR digit/letter swaps), `Thumb` (change detection). |
| `DataStore.swift` | Loads/caches WFInfo price + relic feeds, relic EV maths, radshare EV, pick-advisor ranking (`layout`), price search. |
| `Overlay.swift` | Click-through overlay panel: reward cards, relic badges, relic detail (odds) card, messages. Level is above the CrossOver fullscreen shielding window. |
| `Views.swift` | Menu content, Relics/Prices/Last scan/Settings views. |
| `Updater.swift` | Checks GitHub Releases of `Aprexer/RelicLens`. On the user's click: downloaded app → downloads the release's `RelicLens.zip`, verifies bundle ID, version, signature (and team, if signed by one), swaps the app and relaunches; source folder → fast-forwards a clean git checkout to the tag (or downloads the source tarball), then runs `build.command`. |

## Key facts the code relies on

- **EE.log path:** `~/Library/Application Support/CrossOver/Bottles/<bottle>/drive_c/users/<user>/AppData/Local/Warframe/EE.log` (newest one across bottles is picked).
- **Reward screen trigger lines in EE.log:** `Pause countdown done` or `Got rewards` (same as WFInfo).
- **Data feeds (public, WFCD-hosted, ~2-hourly):**
  - `https://api.warframestat.us/wfinfo/prices`: array of `{name, yesterday_vol, today_vol, custom_avg}` (strings).
  - `https://api.warframestat.us/wfinfo/filtered_items`: `{relics: {Era: {Code: {vaulted, rare1, uncommon1, uncommon2, common1..3}}}, eqmt: {Set: {type, vaulted, parts: {Part: {count, ducats, vaulted}}}}, ignored_items}`.
  - Naming quirk: Warframe parts named "Systems/Chassis/Neuroptics" (and Archwing "Systems/Harness/Wings") are priced and shown in-game with " Blueprint" appended. `DataStore.canonical()` handles this.
- **Relic drop chances per item:** Intact 25.33/11/2 %, Exceptional 23.33/13/4 %, Flawless 20/17/6 %, Radiant 16.67/20/10 % (common/uncommon/rare).
- **Relic screen OCR (verified on Ben's real screenshot):** names render as "Lith K12 Relic" under each tile; grid is on the left (x < 0.62 of the window), the selected-relic panel is on the right. OCR sometimes reads "O1" as "01" (handled).
- **Reward screen OCR:** item names in the 0.12–0.80 vertical band, one column per card; matched against all known reward names with a 0.78 similarity threshold.

## Working conventions

- Commit as `Aprexer`. Keep secrets, tokens, personal emails and debug screenshots out of git (see `.gitignore`).
- When adding a feature, update `README.md` and `docs/HANDOFF.md`.
- **Releasing:** bump `CFBundleShortVersionString` (and `CFBundleVersion`) in `Info.plist`, commit, tag `vX.Y` with the same number, push, then publish a GitHub Release from that tag and run `./package.command --upload` to attach `RelicLens.dmg` and `RelicLens.zip` (downloaded-app users can only update to Releases that have the zip). The updater only offers published, non-draft, non-pre-release Releases, and refuses one whose `Info.plist` version doesn't match its tag. A pushed tag alone ships nothing to users.
- Test anything that touches the game on Ben's Mac before pushing a release. The Code tab can't see the game screen; ask Ben to test and read `debug/last_scan.*` for results.
