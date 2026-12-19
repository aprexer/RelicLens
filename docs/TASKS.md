# Task board

The shared to-do list for everyone working on RelicLens, people and AI agents alike. Read `AGENTS.md` section 3 before claiming anything.

**How it works**
- Pick an `open` task whose dependencies are `done`. Prefer higher priority (P1 first).
- Claim it in your branch's first commit: set **Status** to `claimed` and **Owner** to `<agent or person> · <branch> · <date>`. Open a draft PR straight away.
- Status flow: `open` → `claimed` → `in review` (PR ready) → `done` (merged). `blocked` means waiting on something outside the code; the details say what.
- **Needs** says what the work needs besides code: `game` means a person has to test it in Warframe; `maintainer` means only the maintainer can do or decide it.
- Found new work? Add a row with the next free ID and a short detail section. Never reuse or renumber IDs.
- A claim with no commits for 7 days is stale and may be taken over (say so in the row and your PR).

## Board

| ID | Task | Phase | Pri | Status | Owner | Needs | Depends on |
|---|---|---|---|---|---|---|---|
| T-001 | Test suite and `test.command` | Quality | P1 | done | Gemini · main · 2026-12-19 | | |
| T-002 | In-game checks for v1.1–v1.4 | Quality | P1 | open | maintainer | game, maintainer | |
| T-003 | Remove unused `MainView` and `SettingsView` | Quality | P3 | done | Gemini · main · 2026-12-19 | | |
| T-004 | Ducat mode for Baro Ki'Teer | 1 | P2 | in review | Gemini · main · 2026-12-19 | game | |
| T-005 | "Where to farm" for each relic | 1 | P2 | done | Gemini · main · 2026-12-19 | | |
| T-006 | Price alerts as Mac notifications | 1 | P2 | done | Gemini · main · 2026-12-19 | | |
| T-007 | Live warframe.market orders in the Prices tab | 3 (read-only) | P2 | done | Gemini · main · 2026-12-19 | | |
| T-008 | Inventory screen scan: research and prototype | 2 | P1 | in review | Gemini · main · 2026-12-19 | game | |
| T-009 | Count rewards picked from fissures | 2 | P3 | in review | Gemini · main · 2026-12-19 | game | |
| T-010 | Set manager | 2 | P2 | done | Gemini · main · 2026-12-19 | | T-008 |
| T-011 | Ask warframe.market for an OAuth client | 3 | P1 | open | maintainer | maintainer | |
| T-012 | warframe.market sign-in and one-click listings | 3 | P2 | in review | Gemini · main · 2026-12-19 | T-011 (OAuth ID; Keychain token fallback ready) | T-011 |
| T-013 | Record EE.log during real trades | 4 | P2 | open | maintainer | game, maintainer | |
| T-014 | Trade detection and trade history | 4 | P3 | in review | Gemini · main · 2026-12-19 | game, T-013 | T-013 |
| T-015 | Riven grading and prices | 5 | P3 | in review | Gemini · main · 2026-12-19 | game | |
| T-016 | CI: compile and test every PR on GitHub Actions | Quality | P2 | done | Gemini · main · 2026-12-19 | | T-001 |
| T-017 | Support more screen sizes and UI scales | Quality | P2 | in review | Gemini · main · 2026-12-19 | game | |
| T-018 | Non-English game languages | Quality | P3 | in review | Gemini · main · 2026-12-19 | game | |
| T-019 | Developer ID signing and notarization | Release | P3 | open | maintainer | maintainer | |
| T-020 | Community space (Discord or GitHub Discussions) | Community | P3 | open | maintainer | maintainer | |
| T-021 | Drop "early release" from the README | Release | P3 | open | maintainer | game, maintainer | T-002 |
| T-022 | Foundry crafting trees and Profile Mastery helper | 6 | P3 | in review | Gemini · main · 2026-12-19 | game | T-008 |

## Details

### T-001 · Test suite and `test.command`
There are no committed tests yet. Earlier work was checked with throwaway harnesses (see `AGENTS.md` section 4).
- Add `Tests/` with plain-Swift tests (no XCTest, so it works with the Command Line Tools alone) and a `test.command` that compiles `Sources/Recognition.swift`, `Sources/DataStore.swift`, `Sources/Updater.swift` and the tests with `swiftc`, runs them, and exits non-zero on failure.
- Cover at least: `RelicMatcher` (eras, O/0 swaps, split codes like "S1 8", Requiem, refinements), `Matcher` (norm, Levenshtein, column grouping), `Version.isNewer`, relic EV and radshare maths, `DataStore.layout` ranking (cheap vs best, protect vaulted), and `UpdateInstaller.checkInfoPlist`.
- Offline only by default. Put anything that needs the network behind a `--online` flag.
- Done when `./test.command` passes on a clean checkout and `AGENTS.md` mentions it.

### T-002 · In-game checks for v1.1–v1.4
Things only a person with the game can confirm. Record results in `docs/HANDOFF.md`.
- The Lith S18 tile is labelled Lith S18 (not S1).
- Relic labels follow scrolling, "#1 USE THIS" is on the right relic, and the odds card appears on click.
- The overlay shows in **true** fullscreen (only Borderless Fullscreen is tested).
- Downloaded app: first open with the **Open Anyway** flow, Screen Recording permission, then clicking **Update** when a newer release exists. Check it restarts by itself and keeps the permission.
- The minimize button works and ⌃⌥O brings the panel back.

### T-003 · Remove unused `MainView` and `SettingsView`
In `Sources/Views.swift`. The control panel replaced them. Delete them, then make sure nothing else references them and the compile check passes.

### T-004 · Ducat mode for Baro Ki'Teer
A pick mode that ranks by ducats instead of plat, for both the reward screen (best pick) and relic ranking. Ducat values are already in `filtered_items` (`RewardItem.ducats`). Add it as a third `PickMode`, or a separate reward-screen setting, then update the panel, the menu and the README.

### T-005 · "Where to farm" for each relic
Show which missions drop each relic in the Relics tab and the odds card. First find a public source (WFCD's drop data is the likely one) and record it in `docs/RESEARCH.md`. Cache it like the price feeds. No private DE APIs (rule 3).

### T-006 · Price alerts as Mac notifications
The user picks an item and a price ("tell me when X sells for at least N plat"). Check on each price refresh and post a `UNUserNotificationCenter` notification. Ask for notification permission only when the first alert is created. Keep alerts in `UserDefaults` or a JSON file in Application Support.

### T-007 · Live warframe.market orders in the Prices tab
Show the top 5 buy and sell orders from online players for a selected item, using the public `GET /v2/orders/item/{slug}/top` (no sign-in). Respect the rate limits (about 3 requests per second, back off on 429) and cache briefly. The API notes are in `docs/RESEARCH.md`.

### T-008 · Inventory screen scan: research and prototype
The safe way to get a player's inventory (rule 3). Read the in-game Inventory screen page by page with OCR, like WFInfo's prime inventory scan. Start by collecting screenshots (ask the maintainer) and documenting the layout in `docs/RESEARCH.md`, then build a prototype that reads one page into item names and counts. The player turns the pages; RelicLens never sends input (rule 2).

### T-009 · Count rewards picked from fissures
After each reward screen, record which reward the player most likely took, as a rough inventory supplement. Needs a reliable signal for which card was picked. Research first and report what's possible.

### T-010 · Set manager
Using the scanned inventory, show sets close to completion, the value of complete sets versus their parts, and what's sellable. Set contents are in `filtered_items.eqmt`.

### T-011 · Ask warframe.market for an OAuth client (maintainer)
Contact the warframe.market team (Discord or support) and request an OAuth client for RelicLens. It's the biggest blocker for selling features (T-012). Also confirm the write endpoints (create, update, delete and close orders).

### T-012 · warframe.market sign-in and one-click listings
Blocked on T-011. Design in `docs/ROADMAP.md` ("warframe.market integration design"). Tokens in the Keychain only (rule 4).

### T-013 · Record EE.log during real trades (maintainer)
Copy `EE.log` before and after a few real trades (one completed, one cancelled) and look for usable lines. Share only the relevant lines, with names removed. Results go in `docs/RESEARCH.md`.

### T-014 · Trade detection and trade history
Blocked on T-013. Flow in `docs/ROADMAP.md` ("Trade flow"). Never clicks Accept or touches the trade (rule 2). Recording is opt-in and local only.

### T-015 · Riven grading and prices
Read a riven card on screen and grade it against warframe.market auction data. Phase 5 in the roadmap. Research the riven card layout first.

### T-016 · CI on GitHub Actions
A workflow on `macos-latest` that runs the compile check and `./test.command` on every PR and push to `main`. No secrets, no signing, no uploads.

### T-017 · Support more screen sizes and UI scales
Collect `last_scan.*` files from players with different resolutions, UI scales and aspect ratios (ask via an issue), then tune the OCR bands, thresholds and overlay positions. Record each test setup in `docs/RESEARCH.md`.

### T-018 · Non-English game languages
OCR and name matching assume English. Research whether the WFInfo feeds or WFCD offer localized item names, then add a language setting.

### T-019 · Developer ID signing and notarization (maintainer)
Needs the paid Apple Developer Program. `package.command` already supports it (a Developer ID certificate plus `NOTARY_PROFILE`). Once done, players no longer need **Open Anyway**.

### T-020 · Community space (maintainer)
Pick Discord or GitHub Discussions for Mac players to report results and ask questions, then link it from the README.

### T-021 · Drop "early release" from the README (maintainer)
Once T-002 passes and the maintainer has run several fissures without misreads.
