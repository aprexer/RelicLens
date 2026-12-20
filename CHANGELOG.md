# Changelog

Every change that players or contributors would notice goes here, newest first. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions match the GitHub Releases (`vX.Y`).

**Adding an entry:** put one line per change under `Unreleased`, in the right group (Added, Changed, Fixed, Removed, Security). Write it for players, not for code reviewers. When a release ships, the `Unreleased` items move under its version heading (see `AGENTS.md`, section 9).

## [Unreleased]

## [1.10] - 2026-12-20

### Fixed
- **Missing Primes "From Relics" odds are no longer too high** when one relic drops two parts you still need. Each relic gives you only one reward, and RelicLens now counts it that way.
- **Missing Primes is faster.** RelicLens no longer works out your relic odds again every time a live warframe.market price comes in, and it looks up which relics drop each part much faster.

## [1.9] - 2026-12-20

### Added
- **Relic Planner in the Relics tab (`T-023`) & in-game Relic Recommendation list (`T-024`):** pick your squad size (1–4) and refinement, then sort relics by plat value, ducat value, missing items (best for Mastery), best to upgrade (per 100 Void Traces), amount owned or name. Filter to relics you own, 10+ copies, unvaulted, or relics with Prime parts you still need. On the in-game relic selection screen, a compact click-through card also ranks your top owned relics in the current fissure's era (toggleable in **Overlay** settings).
- **Enhanced Fissure Reward cards (`T-025`):** reward cards now include the full set's plat price (`Set Xp`), per-part `OWN 1/1` / `0/2` progress, a `MASTERED` badge (from your Profile Mastery state), `VAULTED`, and `NEED` tags in a compact height.
- **warframe.market order audit & confirmed bulk actions (`T-026`):** flags sell listings whose quantity exceeds your scanned inventory with a red `!` (and a confirmed one-click fix), shows live lowest sell prices next to each listing, displays a **Total listed value** footer, and adds confirmation-gated **Hide All**, **Show All**, **Delete Hidden**, and **Delete All** actions.
- **Inventory filters, live WTS/WTB & filtered totals (`T-027`):** filter owned items by minimum plat (`≥5p / ≥10p / ≥15p`), `>1 owned`, `Vaulted`, `Set complete`, `Listed`, and `Mastered`; lazily shows cached live `WTS`/`WTB` prices for visible rows plus a filtered plat & ducat total footer.
- **Foundry filters, favourites & crafting tree totals (`T-028`):** star favourites, filter by `Ready to build`, `Enough MR`, `Used for crafting`, `★ Favourites`, and `Vaulted`, and see blueprints needed, resources, total credits, and min (parallel) – max (sequential) build times.
- **Mastery Helper "From Relics" exact completion odds & "With Platinum" cheapest-first (`T-029`):** Missing Primes now computes the exact solo probability of completing every missing part from your owned relics (including dual-part `×2` requirements) using the Relic Planner's refinement, alongside live-quoted cheapest-first platinum sorting.
- **Export trades & currency history (`T-030`):** save Trades + Currency History as JSON, Trades as CSV, or Currency History as CSV locally via a standard macOS Save panel in **Trades & Stats**.
- **Persistent top status HUD bar over Warframe (`Control-Option-H`):** a compact, click-through bar at the top center of the game shows live status (ready/watching, scanning, active overlay mode, Live Sync progress, pending trade confirmations) plus a keybind cheat-sheet (`⌃⌥R`, `⌃⌥O`, `⌃⌥H`). Automatically clears the MacBook camera notch and menu bar, and can be hidden or shown anytime with **Control-Option-H**, the ◆ menu, or **Overlay** settings.
- **AlecaFrame-style Missing Primes live buyer view:** selecting any unmastered Prime automatically loads live `warframe.market` online/in-game sellers for every missing part and the full set, compares live missing-parts cost vs. full-set cost (highlighting which saves more plat), gives one-click **Copy `/w`** whisper buttons, direct `warframe.market` links, and **`+1 Bought`** buttons to tick parts into your inventory after trading.
- **Persistent Star Chart & Intrinsics Mastery sync:** enter your in-game Mastery Rank and "Next Rank in XP" once under **Sync Real MR** so RelicLens saves your Star Chart, Steel Path, Railjack and Duviri Intrinsics XP offset — future gear you master automatically advances your real MR bar.
- **Reset local data in About:** clear scanned Mastery & Profile progress, scanned Prime Inventory, or both (with confirmation prompts) right from the **About** tab while keeping your settings, price cache, and trade log.

### Changed
- **Live Sync Profile now skips grey unmastered items automatically:** verified against a real `Show Profile → Equipment` capture, RelicLens strictly pairs `MAX RANK` (and partial `RANK N`) directly beneath each item name instead of using tile brightness (which could trip on a bright Warframe standing behind translucent grey tiles). You can scroll from top to bottom in any sort order with a single **Live Sync Profile (Skips Grey)** button.

### Fixed
- Short 2–4 letter Warframe and weapon names (`Bo`, `Ash`, `Mag`, `Nyx`, `Hek`, `Lex`, `Volt`, `Soma`, `Lato`) are now recognised on Profile and Inventory scans with exact-match filtering.
- **Full Profile Equipment coverage (~828 masterable items):** added **Sentinel Weapons** (24 items), **Amps** (`Mote Amp` + all prisms), **K-Drives**, **Kitguns** (Solaris & Deimos), **Venari / Venari Prime**, and the Railjack **Plexus** to the Mastery catalogue, with automatic cache upgrade on launch.
- Profile Live Sync now reads your in-game **`COMPLETED N/M`** target onto the top Status HUD bar, recovers hovered Rank-30 tiles (`XP ≥ 900,000`), and strips stray 1-character icon prefixes (`A VERITUX`).

## [1.8] - 2026-12-19

### Fixed
- A cancelled trade followed by a second trade for the exact same platinum amount could auto-confirm both from a single platinum change; ambiguous same-amount trades now wait for your click instead of logging twice.
- Old trade screenshots attached to unconfirmed trades are now cleaned up alongside completed trades after your chosen retention period.
- Riven Sniper remembers the most recent 250 auctions in order, so a seller who briefly goes offline isn't forgotten and notified again when they return.
- Unconfirmed detected trades now show an orange badge on **Trades & Stats** and in the ◆ menu, and manual trade scans (`Control-Option-R`) say the trade was staged rather than already recorded.
- Clicking **Sold 1** or refreshing listings in the **Market** tab now updates each row's quantity and price fields right away, and starting RelicLens while offline keeps your saved Keychain token instead of reporting an expired session.

## [1.7] - 2026-12-19

### Changed
- Detected trades are no longer logged the moment the trade confirmation screen appears, because the trade can still be cancelled there. They wait under **Did these trades go through?** in Trades & Stats, and confirm themselves when your platinum changes by the trade's amount. Trades without plat need one click.
- Live Sync turns itself off after 5 minutes with nothing new to read, so it can't keep reading the screen if you forget it.
- Clearing your scanned inventory now asks first.

### Fixed
- Confirming a sale could change a warframe.market listing twice if the first request timed out. RelicLens now only falls back to editing the listing when warframe.market says closing orders isn't available.
- Several warframe.market requests made at the same moment could go out together and break the rate limit.
- warframe.market sign-in now rejects a sign-in link that didn't start in RelicLens, and shows sign-in errors in the Market tab.
- warframe.market sign-ins made through OAuth now renew themselves instead of failing when the access token expires.
- The Riven Sniper's list of auctions it has already told you about no longer grows forever.

## [1.6] - 2026-12-19

### Added
- **AlecaFrame-style Mastery & Primes hub:** promoted to the top of the control panel with three views:
  - **Missing Primes:** inline part-by-part `✓ / ✗` checklists for every Prime Warframe, weapon, sentinel and archwing, exact plat cost to finish just the missing pieces, badges when you already own relics that drop a missing part, best missions to farm unvaulted relics, and inline live `warframe.market` sellers with one-click `/w` copy.
  - **Easiest Mastery Rank-Up Advisor:** ranks every unmastered item in Warframe by an Ease Score (`Ready to Craft`, `Instant Credits`, `Market Blueprint`, `Clan Dojo Lab`, `Easy Prime`, `Boss / Mission Drop`), builds a shortest **"Fastest Path to Next MR"** shopping list, shows step-by-step instructions on how to get each item, and warns when a weapon is needed as a Foundry ingredient for another weapon (`Keep after Rank 30`).
  - **Hands-free Live Profile & Inventory Scroll Sync:** turn on Live Sync and scroll through **Show Profile → Equipment** or **Inventory → Prime Parts / Void Relics** while an in-game HUD counts captured items automatically (plus WFInfo JSON/list import and manual MR/XP sync).

## [1.5] - 2026-12-19

### Added
- **Ducat mode for Baro Ki'Teer:** rank relic picks and fissure rewards by ducats instead of plat, with an optional high-plat warning badge so you don't turn valuable parts into ducats.
- **Where to farm each relic:** mission, bounty, Onslaught, Void Storm and Kuva Siphon drop locations with drop chances in the Relics tab and on the in-game odds card (from WFCD's public drop tables).
- **Live warframe.market orders & price alerts:** select any item in the Prices tab to see the top 5 online buy and sell orders with one-click `/w` whisper copy, and set macOS notification price alerts.
- **Inventory scan, fissure pick log & Prime Set Manager:** scan your Prime Parts inventory page by page, log picked fissure rewards, see `OWNED` and `NEED (X/Y SET)` tags on fissure reward cards, compare complete-set prices against individual parts, and import/export CSV.
- **warframe.market account & listings:** sign in via OAuth2 PKCE (once an OAuth client ID is configured) or a Keychain-stored session token, view your active orders, and post, edit, hide or delete listings with suggested live prices.
- **Trades, currency history & free trading analytics:** opt-in trade confirmation detection and local trade screenshots, user-confirmed listing updates after a sale, Credits & Platinum counter history, and net profit analytics.
- **Rivens tab & overlay:** read single Riven cards or side-by-side Riven Reroll screens with Control-Option-R, grade rolls, compare live similar `warframe.market` riven buyouts, and set Riven Sniper notifications.
- **Foundry, crafting trees & Mastery helper:** browse masterable Warframes, weapons and companions, scan Profile → Equipment pages with OCR, check Mastery Rank XP progress, and see which Prime items you already own parts to craft.
- **Game language setting & ultrawide scaling:** OCR and item matching support 12 Warframe languages (via `warframe.market` localized item names) and narrower column clustering on 21:9 / 32:9 ultrawide displays.
- **Offline test suite & CI:** `./test.command` (`Tests/TestMain.swift`, 95 checks) and a GitHub Actions workflow (`.github/workflows/ci.yml`).
- Contributor guide for people and AI agents: `AGENTS.md`, `CONTRIBUTING.md`, `docs/TASKS.md`, `docs/DECISIONS.md`, this changelog, and pull request and issue templates.
- `CLAUDE.md`, `GEMINI.md` and `.github/copilot-instructions.md` now point to `AGENTS.md`, so every tool follows the same rules.

### Changed
- `RelicMatcher` now also recognises `Vanguard` Prime relics and `Requiem Eterna` relics.
- `docs/HANDOFF.md` is split into an always-current "Current state" and a dated session log.

### Removed
- Unused legacy `MainView` and `SettingsView` views.

## [1.4] - 2026-12-19

### Added
- The RelicLens panel can be minimized to the Dock. Control-Option-O or **Open RelicLens panel** in the ◆ menu brings it back.

## [1.3] - 2026-12-19

### Added
- Ready-to-run app downloads: `RelicLens.dmg` for first installs and `RelicLens.zip` for the updater. Universal (Apple Silicon and Intel).
- The updater can update the downloaded app. It checks the bundle ID, version, code signature and signer, swaps in the new app and restarts.

### Changed
- Debug files for the downloaded app are saved in `~/Library/Application Support/RelicLens/debug` instead of next to the app.
- The README now recommends the download, with the one-time **Open Anyway** step.

## [1.2] - 2026-12-19

### Added
- Updates from GitHub Releases. RelicLens checks at launch and every 6 hours, shows an **Update** button in the panel and the menu, and shows the release notes in **About → Updates**. One click installs the update and restarts.

### Changed
- `build.command` compiles before replacing the app, so a failed build leaves the working app in place.

## [1.1] - 2026-12-19

### Added
- Live relic labels on the relic selection and Void Relics screens, updated as you scroll.
- Pick advisor with **Cheap run** and **Best crack** modes, optional protection for vaulted relics, and green/yellow/red value colours.
- Odds card for the relic you click: drops, plat, ducats, Intact and Radiant chances, plat per crack by refinement, radshare value and the relic's own price.
- Floating control panel (Control-Option-O) that stays above fullscreen games.

### Fixed
- Relic names that the text reader splits are read correctly ("Lith S1 8" is Lith S18, not Lith S1).

## [1.0] - 2026-12-19

### Added
- Reward screen prices: platinum, ducats, 48-hour trade volume, vaulted tag and a best-pick highlight, triggered automatically from `EE.log` or with Control-Option-R.
- Relic browser with plat per crack for each refinement and radshare value.
- Price check for any prime part or set, with a link to live orders on warframe.market.

[Unreleased]: https://github.com/aprexer/RelicLens/compare/v1.10...HEAD
[1.10]: https://github.com/aprexer/RelicLens/compare/v1.9...v1.10
[1.9]: https://github.com/aprexer/RelicLens/compare/v1.8...v1.9
[1.8]: https://github.com/aprexer/RelicLens/compare/v1.7...v1.8
[1.7]: https://github.com/aprexer/RelicLens/compare/v1.6...v1.7
[1.6]: https://github.com/aprexer/RelicLens/compare/v1.5...v1.6
[1.5]: https://github.com/aprexer/RelicLens/compare/v1.4...v1.5
[1.4]: https://github.com/aprexer/RelicLens/compare/v1.3...v1.4
[1.3]: https://github.com/aprexer/RelicLens/compare/v1.2...v1.3
[1.2]: https://github.com/aprexer/RelicLens/compare/v1.1...v1.2
[1.1]: https://github.com/aprexer/RelicLens/compare/818d22e...v1.1
[1.0]: https://github.com/aprexer/RelicLens/commit/818d22e
