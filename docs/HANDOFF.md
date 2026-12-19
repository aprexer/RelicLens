# Handoff: where RelicLens stands (19 Dec 2026)

This picks up from a long chat session that built RelicLens from scratch. Everything below is the state at handoff.

## Status at a glance

| Area | State |
|---|---|
| v1.0 (reward-screen prices) | Built, tested in a real fissure, **pushed to GitHub** |
| v1.1 (live relic labels, pick advisor, odds card, control panel) | Built and running on Ben's Mac, relic labels confirmed working in-game. **Pushed to GitHub and tagged `v1.1`** (19 Dec 2026). No GitHub Release created yet. |
| v1.2 (updater) | **Released** 19 Dec 2026: tag `v1.2` + GitHub Release (the first Release; updater checks Releases only). |
| v1.3 (downloadable app) | **Released** 19 Dec 2026: tag `v1.3` + GitHub Release with `RelicLens.zip` (universal, ad-hoc signed). First version that downloaded-app users have; its updater is the first real end-to-end update test when v1.4 ships. |
| v1.4 (minimize) | **Released** 19 Dec 2026: the control panel can be minimized; ⌃⌥O and the menu restore it. First update that v1.3 downloaded-app users receive through the updater. |
| README for v1.1 | Updated (still marked "early release") |
| Git | This folder is connected to `Aprexer/RelicLens` (`main`). Repo-local identity: `Aprexer <Aprexer@users.noreply.github.com>`, same as v1.0. |
| Roadmap | Written: `docs/ROADMAP.md` (also as a Claude doc: https://claude.ai/artifact/Bm5z9BDeLkZsoEFyWY8tK7) |

## First things to do

0. ~~Connect this folder to GitHub.~~ Done 19 Dec 2026 (`git init`, fetch, reset onto `origin/main`). The v1.1 work shows as uncommitted changes.
1. **Ask Ben to confirm v1.1 works** (including the S18 label above): relic labels appear automatically on the Void Relics screen, update when scrolling, "#1 USE THIS" shows on the cheapest relic, clicking a relic shows the odds card, ⌃⌥O toggles the control panel.
2. ~~Update README.md for v1.1.~~ Done. Remove the "early release" wording only once Ben has run several fissures without misreads.
3. ~~Commit and push v1.1, tag `v1.1`.~~ Done 19 Dec 2026, published before Ben re-tested the S18 fix in-game (his call).
4. ~~Release v1.2 with the updater.~~ Done 19 Dec 2026.
5. **Start Phase 1 or Phase 2** from the roadmap (Ben's priority is relic value and trading; Phase 2 inventory is the safe route to his full inventory).

## Downloadable app (released in v1.3)

- `package.command` builds a universal `dist/RelicLens.app` (arm64 + x86_64, ~800 KB zipped), signs it ad-hoc with a bundle-ID designated requirement, and zips it. `--upload` attaches `RelicLens.zip` to the GitHub Release matching `Info.plist`. Notarization path is ready but unused: Ben has only an Apple Development certificate (no Developer ID / paid program), so users must click **Open Anyway** once. The dev certificate isn't used for public builds because its name contains Ben's email.
- Updater handles downloaded apps: downloads the release asset `RelicLens.zip`, checks bundle ID, version (= tag), `codesign --verify --strict`, and same Team ID when the installed copy has one; stages next to the app and swaps with `replaceItemAt`; relaunches via a tiny shell waiter after quitting. Refuses App Translocation paths (asks to move to Applications) and unwritable folders.
- Debug files for the downloaded app go to `~/Library/Application Support/RelicLens/debug` (not next to the app in /Applications).
- Tested in scratch folders with a local web server standing in for GitHub: install method detection, translocation refusal, version mismatch, tampered signature, different-signer refusal, successful swap with valid signature and no leftovers. **Not tested yet:** the relaunch after an app update, Gatekeeper's first-open flow on another Mac, and whether Screen Recording permission survives an ad-hoc app update (it should, given the bundle-ID requirement).
- Release steps now end with `./package.command --upload`.
- v1.3 also has `RelicLens.dmg` (908 KB, opens to RelicLens + an Applications shortcut), made from the same app as the zip and attached after release. README and release notes point first-time users at the DMG; the zip stays for the updater. `package.command` builds both from now on.

## Updater (released in v1.2)

`Sources/Updater.swift`, plus UI in the About tab (Updates section), a sidebar button and a ◆ menu item when an update exists.

- Checks `api.github.com/repos/Aprexer/RelicLens/releases/latest` 10 s after launch and every 6 hours (toggle in About → Updates). 404 means no releases yet, v1.2 is the first published Release.
- **Update** click: git checkout (clean, on `main`, origin is Aprexer/RelicLens over https or ssh) → `git fetch --tags` + `git merge --ff-only <tag>`. No `.git` → downloads `/tarball/<tag>`, replaces the source files (keeps `RelicLens.app`, `build/`, `debug/`, `build.log`). Then runs `build.command` in the background; the script kills and relaunches RelicLens.
- Refuses dirty checkouts, other branches, forks, missing command line tools, and releases whose `Info.plist` version doesn't match the tag.
- `build.command` now compiles before deleting the old app, so a failed build (including one started by the updater) leaves the working app in place.
- Tested in scratch folders against the real GitHub repo: version maths, live release check, ZIP install v1.0 → v1.1, git install v1.0 → v1.1, all refusal cases, and a failed build keeping the old app. **Not tested end to end yet:** clicking Update in the app. That needs a Release newer than the running version, so the first real test is when v1.3 ships (or a scratch copy built with a lower version, but its build.command restarts the real app).
- Ben's own folder is a clean git checkout on `main`, so the updater would update it too. It refuses while he has uncommitted changes.

## Fixes since the in-game v1.1 test

- **Split relic codes** (`RelicMatcher.match`): OCR read "Lith S18 Relic" as "Lith S1 8 Relic", which matched the real relic **Lith S1**. The matcher now joins a digits-only word onto the code when that gives a real relic ("S1 8" → S18, "S 18" → S18). Tested with a scratch harness (12 cases). Rebuilt into the app on 19 Dec 2026 and included in v1.1. **Still to check in-game:** the S18 tile on the Lith page is labelled Lith S18.

## Ben's setup (what the app has been tested on)

- Apple Silicon MacBook, macOS 26, Xcode installed, Apple Development certificate in the keychain, Homebrew + Node installed.
- Warframe (Steam version) in a CrossOver bottle named **Warframe**. Bottle settings that work: **D3DMetal**, **MSync on**, **DLSS off**, High Resolution Mode off.
  - DirectX 12 in the Warframe launcher **crashes** on this setup: keep DX11.
  - DXMT backend **wouldn't launch** the game: keep D3DMetal.
  - In-game **Dynamic Resolution** fixed the stutter.
- Warframe must be in **Borderless Fullscreen** for the overlay to show on top. v1.1 raised the overlay window level above CrossOver's fullscreen shielding window, which should make true fullscreen work too. **Untested.**
- Ben also runs BlueStacks with a Clash of Clans bot in the background, which costs performance.

## Lessons learned (don't repeat these)

- **AlecaFrame/Overwolf can't run in CrossOver.** Tried in a duplicate bottle: the AlecaFrame installer, Overwolf's own installer, and Overwolf after installing real .NET Framework 4.8 all failed with "Failed to start application". The test bottle was deleted afterwards. The Linux workaround (`LordTalis/alecaframe-linux`) needs a patched Proton `ntdll.dll` plus Valve's pressure-vessel container, neither of which exists on macOS. Don't retry.
- **Windows programs in CrossOver are invisible to Claude's computer-use tools.** Installers and the Warframe launcher can't be clicked by Claude; Ben has to click them.
- **Rebuilding with a different signature drops the Screen Recording permission.** Now solved by signing with Ben's development certificate (see CLAUDE.md).
- **Don't rely on CrossOver's menu bar "Bottle" menu** while a different bottle is selected on screen: it can target the wrong bottle. Use the buttons on the bottle's own page and check confirmation dialogs name the right bottle.
- **Decompiling the official Warframe app to use its API was ruled out** (bannable for all users, and the API is likely protected by app attestation anyway). See CLAUDE.md rule 3.

## Files in this folder that aren't part of the app

- `setup-claude-code.command`, `claude-code-setup.log`: one-time setup used to install the Claude Code CLI. Safe to delete. Ignored by git.
- `debug/`: last scan screenshot and OCR text. Ignored by git.
- `build/`, `RelicLens.app`, `build.log`: build output. Ignored by git.

## Ideas Ben asked for that aren't built yet

- Inventory: his full inventory inside RelicLens (→ Phase 2 screen scan).
- warframe.market: sign in, list items with one click, auto-remove or lower listings after a sale, notifications when something sells (→ Phases 3–4).
- Record the screen during trades as proof (→ Phase 4, opt-in, saved locally only).
- Everything AlecaFrame does, free for all Mac players.
