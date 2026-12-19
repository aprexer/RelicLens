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
- WFInfo relic/equipment feed (relic contents, ducats, vaulted flags): https://api.warframestat.us/wfinfo/filtered_items
- Both verified live and parsed successfully on 19 Dec 2026. Formats are documented in `CLAUDE.md`.

## warframe.market API (v2)

- Community-maintained OpenAPI spec: https://gist.github.com/TobiTenno/64f894cd6cbaf2ff64cc0aa977352cc5
  - Base URL `https://api.warframe.market/v2`; bearer JWT auth; `Platform` header required on most data endpoints.
  - `POST /auth/signin` is marked first-party only and needs an app-check header, so third-party apps shouldn't use password sign-in.
  - OAuth endpoints exist: `/oauth/authorize`, `/oauth/token`, `/oauth/revoke`. RelicLens needs an OAuth client from warframe.market.
  - Read endpoints: `/orders/item/{slug}`, `/orders/item/{slug}/top`, `/orders/my`, `/orders/recent`, `/me`, `/items`, `/item/{slug}/set`, `/versions`, plus riven/lich/sister manifests.
  - The spec shows no create/update/delete/close order endpoints and no WebSocket details.
- Rust client `wf-market` (GPL-3.0): https://docs.rs/crate/wf-market/0.3.3
  - Implements create, update, delete and close (record a sale) for orders, and a WebSocket with order and status events. Chat/message events not shown.
  - Built-in rate limiting (~3 req/s in examples); rate-limited sessions may wait 10–15 minutes.
  - Signs in with email/password, which RelicLens should avoid (see above).

## Trades

- Warframe has no in-game trade history the app can read. AlecaFrame's docs say it records trades while it's open but not how (it has Overwolf's game data).
- Plan: detect the trade window and its result on screen, and record `EE.log` during real trades to look for usable lines. See Phase 4 in `ROADMAP.md`.

## Mac/CrossOver specifics learned in testing

- CrossOver 26.3, D3DMetal backend works for Warframe; DXMT wouldn't launch it; DX12 in the launcher crashed. MSync on.
- Fullscreen Warframe under CrossOver covers other windows with a shielding-level window; overlays need a window level above `CGShieldingWindowLevel()` (implemented in v1.1, untested in true fullscreen) or the game in Borderless Fullscreen (tested, works).
- macOS Screen Recording permission (TCC) is tied to the app's code signature.
- Wine/CrossOver windows aren't exposed as regular macOS apps to accessibility/computer-use tools.

## Ruled out

- **Overwolf/AlecaFrame inside CrossOver:** tried, fails ("Failed to start application"), even with .NET Framework 4.8 installed.
- **Reverse-engineering the official Warframe mobile app's API for inventory:** ruled out. It would mean an unofficial client authenticating as DE's app (bannable for every user), and is likely blocked by app attestation anyway. Use the Inventory screen scan instead.
