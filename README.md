# RelicLens

**A free, open-source Warframe relic helper for Mac.** RelicLens shows you what every relic reward is worth, right on the fissure reward screen, so you always grab the right part. It also helps you decide which relics to crack, sell or trade.

It's built for people playing the Windows version of Warframe on a Mac through CrossOver. Overwolf (and with it AlecaFrame) doesn't run on macOS, and WFInfo is Windows-only, so Mac players have had nothing like them. RelicLens fills that gap with a native Mac app.

> **Status: early release (v1.10).** Everything builds and runs, but screen recognition hasn't yet been tested across many screen sizes and UI scales. If it misreads something, please [open an issue](../../issues) and attach the files from the *Last scan* tab.

---

## Features

### Live relic labels and pick advisor
Open the relic selection screen before a fissure, or the Void Relics screen in your Arsenal, and RelicLens labels every relic it can see. You don't need to press anything. The labels follow you as you scroll.

Each label shows:

- the relic's name and whether it's **VAULTED** or still **IN DROPS**
- **"~X plat to crack"**: the higher of the relic's average drop value and its own market price, which is what you give up by opening it
- its most valuable drop, with its price and its chance from Intact to Radiant
- a colour, relative to the other relics on screen: **green** is cheap to burn, **yellow** is medium, **red** is valuable
- a rank, with **#1 USE THIS** on the recommended relic

Choose how relics are recommended:

- **Cheap run** (default): recommends your least valuable relic, so you spend as little as possible and hope a squadmate opens something better. By default it never recommends a vaulted relic for this.
- **Best crack**: recommends the relic with the highest average plat per crack.
- **Ducat run**: recommends the relic with the highest average ducats per crack for Baro Ki'Teer, and warns on fissure reward cards when a high-ducat part is worth selling for plat instead.

### Odds card & Where to farm
Click a relic in-game and a card appears next to the game's own relic panel with:

- all six drops with rarity, plat and ducats, sorted by value
- each drop's chance at Intact and at Radiant
- the average plat and ducats per crack for each refinement, and the radshare value
- what the relic itself sells for
- the top 3 missions or bounties to farm that relic (when unvaulted)
- a short verdict, such as "Cheapest relic on screen: good one to burn"

### Reward screen prices
When the Void Fissure reward screen appears, RelicLens reads the item names and floats a card under each reward with:

- the average **platinum** price on warframe.market
- the **ducat** value
- **trade volume** over the last 48 hours
- **VAULTED**, **OWNED ×N**, and **NEED (X/Y SET)** tags (once you've scanned your inventory)
- a gold **★ BEST PICK** (or **★ BEST DUCATS**) border on the recommended reward

It triggers automatically when the reward screen opens. You can also press **Control-Option-R** at any time to scan on demand.

### Relic browser
- Search by relic (`Axi A1`), by item (`Nikana Prime`), or by mission (`Apollo`) to see matching relics.
- See each relic's six drops with rarity, owned count, plat, ducats and trade volume.
- See the **average plat and ducats per crack** for Intact, Exceptional, Flawless and Radiant, plus the value for your chosen **squad size** (1–4) and refinement. Squad value is the expected best reward when everyone cracks the same relic.
- See each drop's **chance of at least one copy** across your squad, and how much refining to Radiant adds per 100 Void Traces.
- See **Where to farm** drop chances across Star Chart missions, Sanctuary Onslaught, bounties, Void Storms and Kuva Siphons.
- Sort relics by plat value, ducat value, missing items (best for Mastery), best to upgrade, amount owned or name. Filter to relics you own, 10+ copies, unvaulted, or relics with Prime parts you still need.
- Prices are warframe.market averages from the WFInfo feed.

### Live market orders & price alerts
- Search any prime part, relic or set in the **Prices** tab.
- Click an item to load the **top 5 live buy and sell orders** from online/in-game players on warframe.market, with one-click **Copy `/w`** whisper text.
- Set **macOS notification price alerts** (`≥ N plat` or `≤ N plat`).

### Inventory, Set Manager & Fissure Picks
- Open **Inventory → Prime Parts** in Warframe and click **Scan Inventory Page** as you scroll (RelicLens never clicks or scrolls the game for you), or import/export CSV.
- Optionally record **picked fissure rewards** when the reward timer closes.
- **Set Manager** shows complete sets ready to sell, sets close to completion, whether selling as a set beats selling individual parts, and which relics drop your missing pieces.

### warframe.market listings, Trades & Analytics
- Sign in to your own `warframe.market` account (OAuth2 PKCE once a client ID is issued, or paste your own session JWT stored strictly in the macOS Keychain — never a password).
- View, post, edit, hide or delete listings with prices suggested from live top orders.
- Track **Trades & Stats**: local trade history (detected trades wait until your platinum changes or you confirm them, so cancelled trades aren't logged), opt-in local trade screenshots, user-confirmed listing updates after a sale, Credits & Platinum counter history, and free profit analytics.

### Rivens, Mastery & Missing Primes
- **Mastery & Primes (AlecaFrame-style progress hub)**:
  - **Hands-free Live Scroll Sync**: toggle Live Sync on and scroll through **Show Profile → Equipment** or **Inventory → Prime Parts / Void Relics** while an in-game HUD counts captured items automatically. Live Sync turns itself off after 5 minutes with nothing new to read.
  - **Missing Primes**: inline `✓ / ✗` part pills for every Prime item, exact plat cost to finish only your missing parts, green badges when you already own relics that drop a missing part, best missions to farm unvaulted relics, and inline live `warframe.market` sellers with one-click `/w` copy.
  - **Easiest Mastery Rank-Up Advisor**: builds a shortest **Fastest Path to Next MR** shopping list, ranks every unmastered item by Ease Score (`Ready to Craft`, `Instant Credits` pre-built market weapons, `Market Blueprints`, `Clan Dojo Labs`, `Easy Primes`, `Boss / Mission Drops`), gives step-by-step instructions on how to get each item, and warns when a weapon is needed to craft another weapon (`Keep after Rank 30`).
- **Rivens**: press **Control-Option-R** on a Riven card or Riven Reroll screen (or pick stats manually) to grade rolls (`S`–`D`), compare old vs new rerolls, check live similar `warframe.market` buyouts, and set **Riven Sniper** notifications.

### Control panel
Press **Control-Option-O** to show or hide the RelicLens panel. It floats above the game, even in fullscreen, so you can change settings in the middle of a session. You can also minimize it to the Dock; Control-Option-O brings it back. Its tabs:

- **Overlay**: relic picker & Ducat mode, picked-reward tracking, trade detection, game language (12 languages), and status
- **Mastery & Primes**: Missing Primes checklist, Easiest Mastery Rank-Up advisor, Whole Profile tracker, and Live Scroll Sync
- **Relics**: relic browser and where-to-farm drop tables
- **Prices**: price check, live warframe.market top orders, and macOS price alerts
- **Inventory & Sets**: page-by-page Prime inventory scanner, fissure pick log, and Set Manager
- **Market**: warframe.market Keychain sign-in and listing manager
- **Trades & Stats**: sale confirmations, trade log, currency chart, and free analytics
- **Rivens**: riven grader, reroll comparison, live buyouts, and Riven Sniper
- **Last scan**: what was read from the screen last time, for troubleshooting
- **About**: fair-play summary and updates

### Persistent top status HUD bar
A compact, click-through bar floats at the top center of Warframe so you always know what RelicLens is doing at a glance — whether it's ready and watching, scanning the screen, running Live Sync (with live item counts), showing a reward/relic/riven overlay, or waiting on trade confirmations — alongside a one-line hotkey cheat-sheet so you never forget the shortcuts. Press **Control-Option-H** (or use the toggle in the ◆ menu or **Overlay** tab) to hide or show it at any time.

### Menu bar app
RelicLens lives in the menu bar (◆) and stays out of the way while you play. The panel opens when RelicLens starts, and again if you open the app while it's already running.

### Hotkeys

| Keys | What they do |
|---|---|
| **Control-Option-R** | Scan the screen now (reward screen or relic screen) |
| **Control-Option-O** | Show or hide the control panel |
| **Control-Option-H** | Show or hide the top status HUD bar |

---

## Fair play: no injection, no memory reading

RelicLens is built to stay within Warframe's rules. It works the same way WFInfo has for years on Windows. **It only:**

1. **Reads Warframe's own log file** (`EE.log`). The game writes a line to this text file when the reward screen opens. RelicLens watches for it the way a text editor would.
2. **Takes screenshots** using macOS's ScreenCaptureKit, the same system the built-in screenshot tool uses, and reads the text with Apple's on-device Vision framework.
3. **Downloads public price data** (see [Data sources](#data-sources)) and checks GitHub for RelicLens updates.

**It never** reads or writes the game's memory, injects code, hooks into the game, modifies game files, or sends any input to the game. The overlay is a separate, click-through window that floats above the game.

Digital Extremes' third-party software policy still says to use any third-party tool *at your own risk*. RelicLens is a fan-made project, and it isn't endorsed by or affiliated with Digital Extremes.

---

## Requirements

- **macOS 14 Sonoma or later** (Apple Silicon or Intel)
- Only if you build it yourself: **Xcode** or the Xcode Command Line Tools (`xcode-select --install`)
- **Warframe running through CrossOver**. The log file is found automatically in any CrossOver bottle.
- An internet connection, for price data

---

## Install

### Download the app (easiest)
1. Go to the [latest release](../../releases/latest) and download **`RelicLens.dmg`**.
2. Open it and drag **RelicLens** onto the **Applications** shortcut, then eject the disk image.
3. Open it. The first time, macOS says it can't check the app for malware, because RelicLens isn't notarized by Apple (that needs a paid developer account). To open it anyway:
   1. Click **Done**.
   2. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the RelicLens message.
   3. Confirm with your password or Touch ID.

   You only do this once. It works on Apple Silicon and Intel Macs. After that, updates install from inside RelicLens, so you never download it again.

### Build it yourself
If you'd rather build from the source code, it takes about 30 seconds:

```bash
git clone https://github.com/aprexer/RelicLens.git
cd RelicLens
./build.command
```

Or download the source ZIP from GitHub, unzip it, and double-click **`build.command`** in Finder.

The script compiles the app with Apple's Swift compiler, creates `RelicLens.app` in the same folder, signs it locally and opens it. Run it again any time to rebuild. An app you build yourself opens without the warning above.

### Updates
RelicLens checks GitHub for new releases when it starts and every 6 hours. When one is out, an **Update to vX.Y** button appears in the panel and the ◆ menu. Click it and RelicLens downloads the new version, installs it and restarts:

- **Downloaded app:** it downloads the new `RelicLens.zip` (the same app as the DMG, in the format the updater uses), checks it's a genuine, correctly signed RelicLens of the right version, and swaps it in for the old app. Keep RelicLens in your Applications folder for this to work.
- **Built yourself with `git clone`:** it moves your copy to the new release with git, then rebuilds.
- **Built yourself from a source ZIP:** it downloads the release's source code, replaces the old source files, then rebuilds.

Your settings, debug files and price cache are kept. If a rebuild fails, your current version stays in place and the reason is in `build.log`.

It won't touch a git copy that has changes you haven't committed, is on a branch other than `main`, or is a fork. Update those with git yourself. You can turn off automatic checks in **About → Updates**.

Versions 1.0 and 1.1 don't have the updater, so update those once by hand: run `git pull` in the RelicLens folder (or download the source ZIP again), then `./build.command`. Or switch to the downloaded app.

### First launch: allow screen recording
macOS will ask for permission to record the screen. RelicLens needs this to read the reward names.

1. Open **System Settings → Privacy & Security → Screen & System Audio Recording**.
2. Turn on **RelicLens**.
3. Quit RelicLens from the ◆ menu and open it again.

If you switch between a downloaded copy and one you built, macOS may ask again. If it still won't capture, remove RelicLens from that list with **–**, add it back with **+**, and reopen it.

---

## Using it

1. Open RelicLens. A ◆ appears in your menu bar and the control panel opens. Press **Control-Option-O** to hide it.
2. Before a fissure, open the relic selection screen. Labels appear on every relic, and **#1 USE THIS** marks the recommended one. Click a relic to see its odds card.
3. When the fissure reward screen opens, a price card appears under each reward for 15 seconds. You can change how long in the **Overlay** tab.
4. If the labels or cards don't show up, press **Control-Option-R**.

### Tips
- **Fullscreen.** Set Warframe to **Borderless Fullscreen**. That's the tested setup. RelicLens also tries to draw above true fullscreen, but that hasn't been tested yet.
- **Item Labels.** Make sure item names are visible on the reward screen.
- **Fresh prices.** Prices update every 2 hours. Use **Refresh prices** in the menu or the Overlay tab to update them now.

### Performance
RelicLens is built to stay light on the game:

- It only looks at the screen while Warframe is the app in front.
- It skips the screen check when the picture hasn't changed.
- It runs a quick, cheap read first, and only does a full text read when a relic screen is actually open.

By default it checks every 2 seconds. If your Mac is struggling, set a longer interval in the **Overlay** tab, or turn off the live labels and press **Control-Option-R** when you need them.

---

## How it works

| Step | What happens | Code |
|---|---|---|
| Detect rewards | Watches `EE.log` for `Pause countdown done` / `Got rewards` | `Engine.swift` (`LogWatcher`) |
| Detect relic screens | While Warframe is in front, checks the screen every few seconds and skips unchanged frames | `Engine.swift` (`LiveScanner`) |
| Capture | Screenshots the window titled "Warframe", or the main display if it can't find one | `Capture.swift` |
| Read | Apple Vision reads the text: the middle band for rewards, the whole window for relic screens | `Recognition.swift` (`OCR`) |
| Match rewards | Groups text into one column per reward card and fuzzy-matches it against every known relic reward | `Recognition.swift` (`Matcher`) |
| Match relics | Finds relic names such as "Lith K12 Relic" and fixes common misreads (O/0, split numbers) | `Recognition.swift` (`RelicMatcher`) |
| Rank | Works out each relic's value and ranks them for the chosen pick mode | `DataStore.swift` (`layout`) |
| Show | Draws a transparent, click-through overlay over the game window | `Overlay.swift` |
| Panel | The floating control panel | `ControlPanel.swift` |
| Update | Checks GitHub Releases, pulls the new source and rebuilds | `Updater.swift` |
| Data | Loads, caches and refreshes prices and relic tables | `DataStore.swift` |

Price data is cached in `~/Library/Application Support/RelicLens/`. The last screenshot and the text read from it are saved for troubleshooting: in `~/Library/Application Support/RelicLens/debug` for the downloaded app, or in a `debug` folder next to the app if you built it yourself. **Last scan → Show debug files** opens the right one.

---

## Data sources

- **Prices and relic tables:** the public [WFInfo](https://github.com/WFCD/WFinfo) data feeds hosted by [Warframe Community Developers](https://github.com/WFCD) (`api.warframestat.us/wfinfo/prices` and `/wfinfo/filtered_items`). Prices are averages from [warframe.market](https://warframe.market).
- **Relic drop locations ("Where to farm"):** WFCD's public [`warframe-drop-data`](https://github.com/WFCD/warframe-drop-data) service (`drops.warframestat.us/data/info.json` and `/data/all.slim.json`), derived from Digital Extremes' published drop tables.
- **Masterable equipment and crafting trees:** WFCD's public [`warframe-items`](https://github.com/WFCD/warframe-items) category JSONs (`raw.githubusercontent.com/WFCD/warframe-items/master/data/json/*.json`).
- **Live orders, listings, riven auctions and localized item names:** [warframe.market](https://warframe.market)'s public API (`api.warframe.market/v2/orders/item/{slug}/top`, `/v2/items`, `/v2/riven/weapons`, `/v2/riven/attributes`, `/v1/auctions/search`, and authenticated `/v2/me`, `/v2/orders/my`, `/v2/order` only when you sign in).
- **Relic drop chances:** the standard per-item chances for each refinement level (for example, Radiant: rare 10%, each uncommon 20%, each common 16.67%).
- **Updates:** RelicLens asks GitHub's public API for the latest release of `aprexer/RelicLens`. Nothing about you or your game is sent.

Market prices are averages and can be manipulated on low-volume items. Check live orders before a big trade.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| "EE.log not found" | Launch Warframe at least once in CrossOver, then click **Find EE.log again** in the **Overlay** tab. |
| Nothing happens on the reward screen | Check the status dots at the bottom left of the panel. If screen access is missing, allow Screen Recording, then press **Control-Option-R**. |
| No labels on the relic screen | Make sure **Label relics automatically** is on in the **Overlay** tab and Warframe is the app in front, or press **Control-Option-R**. |
| Overlay doesn't appear over the game | Switch Warframe to **Borderless Fullscreen**. |
| A relic is labelled with the wrong name | Open the **Last scan** tab and click **Show debug files**. Attach both files to an issue. |
| Wrong or missing items | Open the **Last scan** tab and click **Show debug files**. Attach `last_scan.png` and `last_scan.txt` to an issue. |
| Prices say "couldn't download" | Check your internet connection. The last downloaded prices are used until the download works again. |
| Update says it can't run | Read the message in **About → Updates**. Usually the folder has your own changes, or the Xcode Command Line Tools are missing (`xcode-select --install`). |

---

## Roadmap

- [x] Reward screen prices (v1.0)
- [x] Live relic labels, pick advisor, odds card and control panel (v1.1)
- [x] Where to farm each relic, ducat mode for Baro Ki'Teer, live warframe.market top orders, price alerts as Mac notifications (v1.5)
- [x] Inventory scanning, picked-reward log, Prime set manager, warframe.market Keychain listings, trade analytics, riven grader/sniper, and Foundry/Mastery helper (v1.5)
- [x] Support for 12 non-English game languages and ultrawide column scaling (v1.5, needs broader in-game testing)
- [ ] warframe.market official OAuth client ID (waiting on warframe.market; Keychain JWT token sign-in works meanwhile)
- [ ] Test OCR across more resolutions, UI scales and screens
- [ ] Signed, notarised download

The full plan is in [`docs/ROADMAP.md`](docs/ROADMAP.md).

Contributions are welcome, from people and from AI coding agents. Start with [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`AGENTS.md`](AGENTS.md) (the shared rules), pick a task from [`docs/TASKS.md`](docs/TASKS.md), and see [`CHANGELOG.md`](CHANGELOG.md) for what changed in each version.

---

## License

Copyright © 2026 **aprexer**

RelicLens is free software, released under the **[GNU General Public License v3.0](LICENSE)**. You can use, study, share and modify it. If you distribute it or a modified version, you must keep it open source under the same license and keep this copyright notice.

Warframe and all related names are trademarks of Digital Extremes Ltd. RelicLens is an unofficial, fan-made project and isn't affiliated with Digital Extremes, warframe.market, Overwolf, AlecaFrame or WFInfo.
