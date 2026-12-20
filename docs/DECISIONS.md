# Decision log

Settled decisions and why they were made, so nobody (person or agent) has to rediscover or re-argue them. If you think one should change, open an issue or a PR that adds a new entry superseding it. Don't quietly work around it.

**Format:** a numbered entry with date, status (`accepted`, or `superseded by D-NNN`), the decision, why, and what it means in practice. Add new entries at the bottom with the next number.

---

### D-001 · Fair play: read the screen and EE.log, nothing else
*2026-12-19 · accepted*
- **Decision:** RelicLens only reads screen pixels (ScreenCaptureKit plus Apple Vision OCR) and Warframe's `EE.log` text file. It never reads or writes game memory, injects code, hooks the game, modifies game files, sends input to the game, or automates trades.
- **Why:** this is the approach WFInfo has used on Windows for years, which DE staff have said is acceptable. Anything more invasive risks players' accounts.
- **In practice:** the fair-play rules in `AGENTS.md` section 1. Features that can't be built within them don't get built.

### D-002 · No Overwolf or AlecaFrame inside CrossOver
*2026-12-19 · accepted*
- **Decision:** don't try to run Overwolf or AlecaFrame in CrossOver. Build native equivalents instead.
- **Why:** tested in a separate bottle. The AlecaFrame installer, Overwolf's installer, and Overwolf with .NET Framework 4.8 installed all failed with "Failed to start application". The Linux workaround depends on a patched Proton `ntdll.dll` and Valve's pressure-vessel container, which don't exist on macOS.
- **In practice:** don't retry. Details in `docs/RESEARCH.md`.

### D-003 · No game-memory or private-API data, even read-only
*2026-12-19 · accepted*
- **Decision:** inventory and account data never come from game memory (including read-only snapshots like the one Overwolf's Game Events Provider takes) or from DE's private APIs (for example, the official app's). Inventory comes from scanning the in-game Inventory screen (T-008).
- **Why:** whatever standing Overwolf has with DE doesn't extend to other programs. Reading game memory ourselves, or authenticating as DE's app, risks bans for every user. The official app's API is also likely protected by app attestation.
- **In practice:** treat requests for memory reading or private-API access as out of scope, however they're framed.

### D-004 · Native Swift, no Xcode project, Apple frameworks only
*2026-12-19 · accepted*
- **Decision:** the app is plain Swift built by one `swiftc` call (`build.command`, `package.command`). There's no Xcode project and there are no third-party dependencies.
- **Why:** anyone with the free Command Line Tools can build it in 30 seconds, and there's no supply-chain risk from packages.
- **In practice:** adding a dependency or an Xcode project needs a new decision entry first.

### D-005 · Prices and relic data from the WFInfo public feeds
*2026-12-19 · accepted*
- **Decision:** use `api.warframestat.us/wfinfo/prices` and `/wfinfo/filtered_items` (hosted by WFCD) for prices, ducats, relic contents and vaulted status.
- **Why:** public, maintained, refreshed about every 2 hours, and already shaped for relic tools.
- **In practice:** any new data source is public, documented in the README and `docs/RESEARCH.md`, cached, and polite (User-Agent, backoff).

### D-006 · warframe.market: OAuth, Keychain, confirm before changing listings
*2026-12-19 · accepted*
- **Decision:** signing in to warframe.market uses OAuth (preferred) or a token the user pastes, never a password. Tokens are stored in the macOS Keychain. Listing changes after a detected sale need the user's confirmation until detection is proven reliable.
- **Why:** the `/auth/signin` endpoint is first-party only and needs an app-check header, and storing passwords is unsafe. Automatic changes based on uncertain detection could cost players plat.
- **In practice:** see T-011 and T-012, and the integration design in `docs/ROADMAP.md`.

### D-007 · Updates ship as GitHub Releases, version must equal tag
*2026-12-19 · accepted*
- **Decision:** the updater only considers the latest published GitHub Release (not drafts or pre-releases). Its tag `vX.Y` must match the `CFBundleShortVersionString` inside the release, or the update is refused. Every release attaches `RelicLens.dmg` (first installs) and `RelicLens.zip` (what the updater downloads).
- **Why:** the maintainer decides when users get a version, and a mislabelled release can't cause an endless update loop.
- **In practice:** follow the release steps in `AGENTS.md` section 9.

### D-008 · Public builds are signed ad-hoc
*2026-12-19 · accepted*
- **Decision:** `package.command` signs release builds ad-hoc, with a designated requirement tied to the bundle ID, unless a Developer ID certificate is available.
- **Why:** the maintainer's Apple Development certificate name contains a personal email, which would be embedded in every public copy. It also gives no Gatekeeper benefit outside the maintainer's own Mac. The bundle-ID requirement is meant to keep the Screen Recording permission across updates.
- **In practice:** players click **Open Anyway** once until T-019 (Developer ID plus notarization) is done.

### D-009 · Source installs update by fast-forward only
*2026-12-19 · accepted*
- **Decision:** for a git checkout, the updater only fast-forwards a clean `main` whose origin is `aprexer/RelicLens`. It refuses uncommitted changes, other branches and forks. ZIP-of-source installs get the release tarball, which replaces the source files.
- **Why:** never destroy a developer's local work.
- **In practice:** developers update their own checkouts with git.

### D-010 · Licence: GPL-3.0
*2026-12-19 · accepted*
- **Decision:** RelicLens is GPL-3.0, and contributions are accepted under the same licence.
- **Why:** it keeps the tool and every derivative free for players.
- **In practice:** don't add code under an incompatible licence. Credit sources in `docs/RESEARCH.md`.

### D-011 · macOS 14 Sonoma or later
*2026-12-19 · accepted*
- **Decision:** the minimum supported version is macOS 14.
- **Why:** the ScreenCaptureKit screenshot API (`SCScreenshotManager`) and current SwiftUI features need it.
- **In practice:** lowering it needs a new decision and testing on that macOS version.

### D-012 · Mastery comes from Profile screen OCR, never DE's internal profile endpoint
*2026-12-19 · accepted*
- **Decision:** Mastery progress is recorded by reading the in-game **Profile → Equipment** grid with Vision OCR (and manual toggles), never by calling `api.warframe.com/cdn/getProfileViewingData.php`.
- **Why:** DE has no official public profile API. The CDN script used by web profile viewers is undocumented, needs an internal hex account ID, and enforces aggressive IP blocks that can temporarily lock players out of logging into Warframe.
- **In practice:** keep Mastery local and screen-based (rule 3).

### D-014 · Relic value model is documented and matches AlecaFrame's
*2026-12-20 · accepted*
- **Decision:** a relic's value at squad size N is the expected best reward among N cracks, worked out separately for plat and ducats, using the published refinement odds normalised to 100%. Solo (N = 1) is the plain average. "Chance of at least one" is 1 − (1 − p)^N. Plat prices are the WFInfo feed's `custom_avg` (warframe.market average), and ducats come from the WFInfo item feed. Upgrade value is Radiant minus Intact per 100 Void Traces.
- **Why:** it reproduces AlecaFrame's Relic Planner numbers exactly (Neo K7: 8p / 46 ducats at Exceptional, squad 4), and AlecaFrame never says which price it uses. Saying so in the app is a reason to trust RelicLens.
- **In practice:** the maths lives in `Sources/RelicPlanner.swift` with tests. Change the price source only with a new decision, and update the Relics tab text if you do.

### D-013 · WFCD public feeds for relic drop locations and equipment catalogues
*2026-12-19 · accepted*
- **Decision:** relic drop tables come from `drops.warframestat.us/data/all.slim.json` gated by `info.json`'s hash, and masterable equipment / crafting trees come from `WFCD/warframe-items` category JSONs (merged with `filtered_items.eqmt` for Prime sets).
- **Why:** both are public, derived from DE's published drop/item data, fast to download (~322 KB gzipped for all drops; small per-category files avoid timeouts on the monolithic `/items` endpoint), and cacheable offline.
- **In practice:** validate `info.json`'s hash before re-downloading `all.slim.json` and cache parsed outputs in `~/Library/Application Support/RelicLens/`.
