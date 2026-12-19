# Research notes

Findings gathered while building RelicLens (Dec 2026), in our own words, with links to the sources. Re-check anything time-sensitive before relying on it.

## Prior art

- **WFInfo** (Windows, open source, WFCD). Reads fissure reward screens with OCR and shows platinum and ducat values; auto mode watches `EE.log`; has relic and equipment panels, a prime inventory scan, and warframe.market helpers. Its FAQ says it injects nothing and links a DE staff confirmation that it's allowed. RelicLens uses the same approach and WFInfo's public data feeds.
  - https://github.com/WFCD/WFinfo
  - https://random-facades.github.io/WFInfo
  - Auto-detect lines in its source: `Pause countdown done`, `Got rewards`.
- **AlecaFrame** (Windows, Overwolf app). Features listed on its site and docs: foundry helper, item details, crafting trees, inventory manager with one-click warframe.market listings, relic planner, set manager, relic overlay, riven overlay/explorer/finder/sniper, mastery helper, stats and trading history, and trading analytics (the market-analysis part is for Patreon supporters). Four overlays: Relic Recommendation, Relic Rewards, Chat Riven, Riven Reroll.
  - https://alecaframe.com
  - https://docs.alecaframe.com/features/overview
  - https://docs.alecaframe.com/overlays/overview
  - https://docs.alecaframe.com/faq: inventory/account data comes through Overwolf and only refreshes at login or loading screens.
- **Overwolf** supports Windows only (its support pages say macOS isn't supported).
  - https://support.overwolf.com/support/solutions/articles/9000177155-general-issues-and-solutions
- **alecaframe-linux** (LordTalis). Runs AlecaFrame on Linux by patching Proton's 64-bit `ntdll.dll` so Overwolf 0.311's .NET browser host can start, running Overwolf inside Valve's pressure-vessel container next to the game, and requiring `ptrace_scope = 0`. In-game overlays (including relic-reward OCR) still don't work under DXVK there. None of it carries over to macOS/CrossOver.
  - https://github.com/LordTalis/alecaframe-linux
- **voidstonks** and others: OCR inventory scanning from screenshots for players who can't run overlay tools. Confirms the screen-scan route for inventory.
  - https://github.com/edelaf01/voidstonks

## Data sources used by RelicLens

- WFInfo price feed (warframe.market averages + 2-day volume): https://api.warframestat.us/wfinfo/prices
- WFInfo relic/equipment feed (relic contents, ducats, vaulted flags, set part counts): https://api.warframestat.us/wfinfo/filtered_items
- Both verified live and parsed successfully on 19 Dec 2026. Formats are documented in `AGENTS.md`.
  - Note: `filtered_items.relics` now includes a fifth Prime era, `Vanguard` (`C1`, `E1`, `M1`, `P1`), alongside `Lith`, `Meso`, `Neo` and `Axi`. `RelicMatcher` currently lists `Lith`/`Meso`/`Neo`/`Axi`/`Requiem` and will need `Vanguard` added.
  - `filtered_items.eqmt` already holds all 164 Prime sets with `type`, `vaulted` and required `count` per part (including `2` for dual-weapon parts), which is enough to power the Phase 2 set manager without an extra feed.

## Relic drop locations ("Where to farm", Phase 1)

- WFCD's public drop-data service (`warframe-drop-data`, parsed from DE's official public drop tables):
  - https://github.com/WFCD/warframe-drop-data
  - Cache check: `https://drops.warframestat.us/data/info.json` (94 bytes: `{hash, timestamp, modified}`). Only re-download the drop table when `hash` changes.
  - All drops in one file: `https://drops.warframestat.us/data/all.slim.json` (~322 KB gzipped over the wire, 4.8 MB uncompressed; flat array of `{place, item, rarity, chance}`).
  - Verified live on 19 Dec 2026: covers Star Chart mission rotations, Sanctuary Onslaught / Elite Sanctuary Onslaught, Open World and Höllvania bounties, Void Storms, and Kuva Siphon / Flood in one feed.
  - Two quirks to strip when parsing:
    1. `place` wraps game modes in HTML bold tags (for example `Mercury/Apollodorus (<b>Survival</b>), Rotation B`).
    2. Pre-refined drops include refinement in `item` (for example `Axi A24 Relic (Radiant)` in Elite Sanctuary Onslaught). Kuva Siphon/Flood list `Requiem Eterna Relic`.

## warframe.market API (Phases 1, 3 and 5)

- Community-maintained OpenAPI spec: https://gist.github.com/TobiTenno/64f894cd6cbaf2ff64cc0aa977352cc5
  - Base URL `https://api.warframe.market/v2`; standard `{apiVersion, data, error}` envelope; bearer JWT auth; send `Platform: pc`, `Language: en` and `User-Agent: RelicLens/<version>`.
  - `POST /auth/signin` is marked first-party only and needs an app-check header, so third-party apps shouldn't use password sign-in.
  - OAuth endpoints exist: `/oauth/authorize`, `/oauth/token`, `/oauth/revoke`. RelicLens needs an OAuth client from warframe.market.
  - Public read endpoints (verified live 19 Dec 2026):
    - `GET /v2/versions`: collection hashes (`items`, `rivens`, `liches`, `sisters`, `missions`, `npcs`) for cache invalidation.
    - `GET /v2/items`: 4,005 tradeable items (~1.69 MB uncompressed) with `id`, `slug` and `i18n`. Checked all 772 item names in WFInfo's price feed against `/v2/items`: every single one matches RelicLens's current slug rule (`&` → `and`, strip `'`, `-` and spaces → `_`), and Warframe component slugs work both with and without `_blueprint` (`ash_prime_systems_blueprint` and `ash_prime_systems` resolve to the same `itemId`).
    - `GET /v2/orders/item/{slug}/top`: returns `{data: {buy: [...], sell: [...]}}` with up to the top 5 online/in-game buy and sell orders (`platinum`, `quantity`, `perTrade`, `user.ingameName`, `user.status`, `user.reputation`). Ready to use for T-007 without authentication.
  - Authenticated order endpoints (from community clients such as GPL-3.0 `wf-market` https://docs.rs/crate/wf-market/0.3.3; confirm with warframe.market before shipping Phase 3):
    - Read: `GET /v2/me`, `GET /v2/orders/my`, `GET /v2/orders/user/{slug}`.
    - Write (singular `/v2/order`): `POST /v2/order` (create), `PATCH /v2/order/{id}` (edit price/quantity/visibility), `DELETE /v2/order/{id}` (delete), and order close routes to record sales.
    - Rate limit: stay at or below ~3 requests/second with exponential backoff on 429 (rate-limited sessions may wait 10–15 minutes).
  - Riven endpoints (Phase 5, verified live 19 Dec 2026):
    - Weapon and stat catalogues are on v2: `GET /v2/riven/weapons` (~165 KB: `slug`, `rivenType`, `disposition`, `reqMasteryRank`) and `GET /v2/riven/attributes` (~16 KB: `slug`, `prefix`, `suffix`, `positiveIsNegative`, weapon exclusions).
    - Live riven auction search is still on v1 (`/v2/auctions/search` returns 404): `GET https://api.warframe.market/v1/auctions/search?type=riven&weapon_url_name={slug}&buyout_policy=direct&sort_by=price_asc` returns `payload.auctions` with prices, rolls, ranks, attributes and owner status.

## Inventory and picked-reward tracking (Phase 2)

- **Inventory grid OCR (`T-008`):** unlike WFInfo on Windows (which needed per-theme colour thresholding for Tesseract), Apple's `VNRecognizeTextRequest` already reads Warframe's 5-column grid labels and top-left `×N` / `xN` stack badges directly on Retina captures (verified on the 3600×2338 Void Relics capture: tiles without a badge have count `1`, and OCR outputs either `×` or `x`). Still need screenshots of Inventory → Prime Parts to confirm how crafted Warframe components vs blueprints are labelled on tiles.
- **Picked fissure rewards (`T-009`):** checked WFInfo's `Data.cs` and `Main.cs`. `EE.log` does **not** record which reward item a player clicked. Instead, `EE.log` logs `Relic timer closed` when the selection countdown ends and `MatchingService::EndSession` at session end; WFInfo records the mouse click position while reward cards are up and commits that slot on `Relic timer closed`. On macOS, RelicLens can look for `Relic timer closed` in `EE.log` and read the selected-card highlight / player badge on screen just before the timer closes (needing no extra TCC permissions beyond Screen Recording).

## Trades and currency counters (Phase 4)

- Warframe has no in-game trade history the app can read, and `EE.log` does not log traded item names or platinum totals in plain text (still worth recording `EE.log` around a real trade in T-013 to check for a reliable trigger line when a trade starts or completes).
- Verified on the existing 3600×2338 scan: Vision OCR already reads the top-right Credits and Platinum counters in menus (`x ≈ 0.79–0.85, y ≈ 0.04–0.05`). Combined with reading Warframe's final "Accept Trade" confirmation box on screen, trade detection and plat-delta checks look practical without touching anything outside screen + `EE.log`.

## Foundry, crafting trees and mastery (Phase 6)

- **DE profile data check:** DE has no official public profile API. Community profile viewers use an undocumented internal CDN endpoint (`api.warframe.com/cdn/getProfileViewingData.php?playerId=<hex_id>`), which requires an internal hex account ID and enforces strict IP rate-limiting that can temporarily block game login. Under rule 3 (`D-003`), RelicLens must **not** call it. Instead, Mastery tracking should scan the in-game **Profile → Equipment** grid with OCR (the same approach WFInfo's `MasterIt` / `ProcessProfileScreen` uses).
- **Crafting ingredients and item metadata:** WFCD's public `https://api.warframestat.us/items/{name}` (built from `WFCD/warframe-items`, https://github.com/WFCD/warframe-items) provides resolved `components` (name + `itemCount`), `buildPrice`, `masterable` and `masteryReq`, plus localized `i18n` item names for T-018.

## Mac/CrossOver specifics learned in testing

- CrossOver 26.3, D3DMetal backend works for Warframe; DXMT wouldn't launch it; DX12 in the launcher crashed. MSync on.
- Fullscreen Warframe under CrossOver covers other windows with a shielding-level window; overlays need a window level above `CGShieldingWindowLevel()` (implemented in v1.1, untested in true fullscreen) or the game in Borderless Fullscreen (tested, works).
- macOS Screen Recording permission (TCC) is tied to the app's code signature.
- Wine/CrossOver windows aren't exposed as regular macOS apps to accessibility/computer-use tools.

## Ruled out

- **Overwolf/AlecaFrame inside CrossOver:** tried, fails ("Failed to start application"), even with .NET Framework 4.8 installed.
- **Reverse-engineering the official Warframe mobile app's API for inventory:** ruled out. It would mean an unofficial client authenticating as DE's app (bannable for every user), and is likely blocked by app attestation anyway. Use the Inventory screen scan instead.
