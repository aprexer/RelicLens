# RelicLens roadmap

RelicLens can cover nearly all of AlecaFrame's feature set on Mac. Two things work differently: inventory has to come from reading screenshots instead of the game's memory, and selling on warframe.market needs a proper OAuth client from warframe.market instead of a stored password.

Shared version of this plan (with diagrams): https://claude.ai/artifact/Bm5z9BDeLkZsoEFyWY8tK7

## AlecaFrame features mapped to RelicLens

| AlecaFrame feature | What it does | How RelicLens does it on Mac | Phase |
|---|---|---|---|
| Relic Rewards overlay | Prices when you pick a fissure reward | EE.log trigger + screenshot + text reading | Done (v1.0) |
| Relic Recommendation overlay / Relic Planner | Which relic to open next | Live relic labels, pick advisor, odds card | Done (v1.1) |
| Warframe/weapon details | Drops and where to get parts | Relics tab drop tables; add "where to farm" from WFCD drop data | 1 |
| Inventory manager | Lists sellable items, one-click listing | Read the in-game Inventory screen page by page (like WFInfo's prime inventory scan), plus counts from rewards picked | 2 |
| Set manager | Sets near completion, sell complete sets | Built on the scanned inventory + set contents | 2 |
| Warframe.Market tab | Your listings and contracts | Sign in to warframe.market, show and manage your orders | 3 |
| One-click listing | Post an item for sale | Create an order through the warframe.market API, price suggested from live top orders | 3 |
| Stats and trading history | Trades, plat, credits, ducats over time | Read the plat/credit counter shown in menus; log each detected trade | 4 |
| Trading Analytics (Patreon on AlecaFrame) | Profit, partners, market analysis | Built from the user's own trade log, free | 4 |
| Riven overlay (chat + reroll) | Grades stats, similar prices, compares rerolls | Read the riven card on screen; grade with warframe.market auction data | 5 |
| Riven explorer | Filter, grade, list rivens | Scanned rivens + warframe.market auctions | 5 |
| Riven finder / sniper | Find or get alerted on rivens for sale | Poll warframe.market auctions, Mac notification on a match | 5 |
| Foundry helper / crafting trees | Unlocks, missing parts | Needs full inventory: screen scan of Foundry/Arsenal, or manual entry | 6 |
| Mastery helper | What raises your MR | DE's public profile data (needs checking) or the scanned inventory | 6 |

## AlecaFrame parity, from its docs (2026-12-20)

A field-by-field read of AlecaFrame's 23 docs pages found that its edge is Overwolf's inventory feed, not its interface. Most of what's left is interface and maths that RelicLens can match within the fair-play rules. Tasks T-023 to T-031 track it.

| AlecaFrame | RelicLens now | Gap | Task |
|---|---|---|---|
| Relic Planner: squad size, refinement, 7 sorts, filters, "at least one" odds | Done (squad 1–4, refinement, 7 sorts, 4 filters, odds per drop, synced with overlay) | Favourites | T-023 |
| Relic Recommendation overlay | Done (labels every visible relic + ranked top-7 owned relics card for the fissure's era) | In-game check | T-024 |
| Relic Rewards overlay | Done (plat, ducats, full set plat, owned/needed per part, mastered, vaulted, best pick) | In-game check | T-025 |
| Warframe.Market tab | Done (orders, edit, Sold 1, `!` owned-vs-listed audit, lowest price per order, total listed value, confirmed bulk show/hide/delete) | Live OAuth write check (T-011) | T-026 |
| Inventory tab | Done (scanned list, sets, CSV, 6 filters, lazy live WTS/WTB per visible row, filtered plat/ducat totals) | — | T-027 |
| Foundry | Done (catalogue, crafting trees, 5 filters + favourites, blueprint/resource/credit/min-max build-time totals) | — | T-028 |
| Mastery Helper | Done (rank-up advisor, Missing Primes live buyer, exact solo completion odds from owned relics + cheapest-first platinum sort) | — | T-029 |
| Stats | Done (currency chart, trade log, local CSV & JSON export via Save panel) | — | T-030 |
| Relic Inventory API | — | Optional import from AlecaFrame users' public token | T-031 (decision) |

**Where RelicLens already leads:** the value model is documented (D-014), all analytics are free, detected trades wait until they complete, and listing changes always ask first.

**Ruled out:** Overwolf's inventory feed and the Linux ProtonHax route (D-002, D-003), and anything that needs input into the game, such as AlecaFrame's Ctrl+Tab overlay interaction. RelicLens overlays stay click-through, and interaction happens in the panel.

## Phases

| Phase | Ships | Gate |
|---|---|---|
| Done | Reward prices, live relic labels, pick advisor, odds card, control panel (v1.0–v1.1) | — |
| 1. Relic polish | Where to farm each relic, ducat mode for Baro Ki'Teer, price alerts as Mac notifications | — |
| 2. Inventory and sets | Inventory screen scan, reward-pick counts, set manager, sellable-value totals | — |
| 3. warframe.market account | OAuth sign-in, your listings, one-click list at a live price, edit/hide/delete | OAuth client approved by warframe.market |
| 4. Trades and stats | Trade detection, opt-in trade clips, confirm-to-update listings, plat history, analytics | Reliable trade signals found (EE.log and/or screen) |
| 5. Rivens | Riven grading, similar auction prices, reroll compare, sniper alerts | — |
| 6. Foundry and mastery | Foundry/Arsenal scan or manual entry, crafting trees, mastery helper | DE public profile data checked |

Phases 1 and 2 can start now. Phase 3 waits on warframe.market, so that request should go out first. Each phase ships as its own GitHub release after Ben tests it.

## warframe.market integration design

API: `https://api.warframe.market/v2`. RelicLens only ever acts on the signed-in user's own account.

**Sign-in**
- Preferred: OAuth ("Sign in with warframe.market"). The user logs in on warframe.market's page; RelicLens gets a token. No password ever enters RelicLens.
- Fallback until OAuth is approved: the user pastes their own session token into Settings.
- Tokens live in the macOS Keychain, refreshed via `POST /auth/refresh`. "Sign out" revokes and deletes them.

**Reads (no sign-in)**
- Top 5 buy/sell orders from online players: `/orders/item/{slug}/top`. Used for "sell now" and "list at" prices.
- Item catalogue and set contents: `/items`, `/item/{slug}/set`, cache-invalidated via `/versions`.

**Account actions (signed in)**
- Your listings: `/orders/my`; profile and status: `/me`.
- One-click listing from Inventory and Set manager, with an editable suggested price.
- Edit price or quantity, hide, delete.
- After a detected sale: lower the quantity, or close the order so it counts as sold.
- Write endpoints aren't in the published v2 spec; client libraries use them (create/update/delete/close order). Confirm with warframe.market before shipping Phase 3.

**Notifications (macOS)**
- A sale or trade was detected, with what was recorded and the listing change offered.
- Price alerts the user sets.
- Riven sniper matches (Phase 5).
- Buyer messages only if the API exposes them (unconfirmed).

**API manners**
- About 3 requests/second at most, exponential backoff on rate limits (sessions can be locked 10–15 minutes).
- Cache anything that rarely changes.

## Trade flow (Phase 4)

1. Trade window seen on screen → optionally start a local recording of the Warframe window (opt-in, never uploaded).
2. Trade not completed → discard the clip.
3. Trade completed → read items and platinum from the screen (+ EE.log lines, if Phase 4 research finds any).
4. Matches one of the user's listings? → notification asking to update the listing (lower quantity or close the order). Auto mode only later, once detection is proven.
5. Doesn't match a listing → log the trade only.
6. Either way → notify and save to trade history.

RelicLens never clicks Accept, types in chat, or touches the trade itself.

First step of Phase 4: record EE.log during a few real trades to see what, if anything, the game logs.

## Decisions waiting on Ben

- [ ] Contact the warframe.market team (Discord or support) to request an OAuth client for RelicLens. Biggest blocker for selling features.
- [ ] Default after a detected sale: ask every time (recommended at first) or auto-update with a notification.
- [ ] Trade recordings: on or off by default, and how long clips are kept (local only).
- [ ] Order of phases 2–6 if trading matters more than inventory.
- [ ] Community space (Discord or GitHub Discussions) for other Mac players.
