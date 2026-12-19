# RelicLens

**A free, open-source Warframe relic helper for Mac.** RelicLens shows you what every relic reward is worth, right on the fissure reward screen, so you always grab the right part. It also helps you decide which relics to crack, sell or trade.

It's built for people playing the Windows version of Warframe on a Mac through CrossOver. Overwolf (and with it AlecaFrame) doesn't run on macOS, and WFInfo is Windows-only, so Mac players have had nothing like them. RelicLens fills that gap with a native Mac app.

> **Status: early release (v1.0).** Everything builds and runs, but reward-screen recognition hasn't yet been tested across many screen sizes and UI scales. If it misreads something, please [open an issue](../../issues) and attach the files from the *Last scan* tab.

---

## Features

### Reward screen prices
When the Void Fissure reward screen appears, RelicLens reads the item names and floats a card under each reward with:

- the average **platinum** price on warframe.market
- the **ducat** value
- **trade volume** over the last 48 hours
- a **VAULTED** tag where it applies
- a gold **★ BEST PICK** border on the most valuable reward

It triggers automatically when the reward screen opens. You can also press **Control-Option-R** at any time to scan on demand.

### Relic browser
- Search by relic (`Axi A1`) or by item (`Nikana Prime`) to see every relic that drops it.
- See each relic's six drops with rarity, plat, ducats and trade volume.
- See the **average plat per crack** for Intact, Exceptional, Flawless and Radiant.
- See the **Radshare value**: what you can expect when four players crack radiant copies and you take the best reward.
- Sort every relic by value to find the ones worth farming, cracking or selling.
- Hide vaulted relics.

### Price check for trading
- Search any prime part or set.
- See average plat, 48-hour volume and ducats.
- Use the **Live orders** button to open the item on warframe.market before a trade.

### Menu bar app
RelicLens lives in the menu bar (◆) and stays out of the way while you play.

---

## Fair play: no injection, no memory reading

RelicLens is built to stay within Warframe's rules. It works the same way WFInfo has for years on Windows. **It only:**

1. **Reads Warframe's own log file** (`EE.log`). The game writes a line to this text file when the reward screen opens. RelicLens watches for it the way a text editor would.
2. **Takes screenshots** using macOS's ScreenCaptureKit, the same system the built-in screenshot tool uses, and reads the text with Apple's on-device Vision framework.
3. **Downloads public price data** (see [Data sources](#data-sources)).

**It never** reads or writes the game's memory, injects code, hooks into the game, modifies game files, or sends any input to the game. The overlay is a separate, click-through window that floats above the game.

Digital Extremes' third-party software policy still says to use any third-party tool *at your own risk*. RelicLens is a fan-made project, and it isn't endorsed by or affiliated with Digital Extremes.

---

## Requirements

- **macOS 14 Sonoma or later** (Apple Silicon or Intel)
- **Xcode** or the Xcode Command Line Tools, to build it (`xcode-select --install`)
- **Warframe running through CrossOver**. The log file is found automatically in any CrossOver bottle.
- An internet connection, for price data

---

## Install

There's no signed download yet, so you build it yourself. It takes about 30 seconds.

```bash
git clone https://github.com/Aprexer/RelicLens.git
cd RelicLens
./build.command
```

Or download the ZIP from GitHub, unzip it, and double-click **`build.command`** in Finder.

The script compiles the app with Apple's Swift compiler, creates `RelicLens.app` in the same folder, signs it locally and opens it. Run it again any time to rebuild.

### First launch: allow screen recording
macOS will ask for permission to record the screen. RelicLens needs this to read the reward names.

1. Open **System Settings → Privacy & Security → Screen & System Audio Recording**.
2. Turn on **RelicLens**.
3. Quit RelicLens from the ◆ menu and open it again.

---

## Using it

1. Open RelicLens. A ◆ appears in your menu bar.
2. Play Warframe as normal. When a fissure reward screen opens, the price cards appear under each reward for 15 seconds. You can change how long in Settings.
3. If the cards don't show up, press **Control-Option-R** while the reward screen is open.
4. Open **◆ → Open RelicLens…** for the Relics, Prices, Last scan and Settings tabs.

### Tips
- **Item Labels.** Make sure item names are visible on the reward screen.
- **Fullscreen.** If the overlay doesn't appear above fullscreen Warframe, switch the game to **borderless windowed** mode.
- **Fresh prices.** Prices update every 2 hours. Use **Refresh prices** in the menu to update them now.

---

## How it works

| Step | What happens | Code |
|---|---|---|
| Detect | Watches `EE.log` for `Pause countdown done` / `Got rewards` | `Engine.swift` (`LogWatcher`) |
| Capture | Screenshots the window titled "Warframe", or the main display if it can't find one | `Capture.swift` |
| Read | Apple Vision reads text from the middle band of the screen | `Recognition.swift` (`OCR`) |
| Match | Groups text into one column per reward card and fuzzy-matches it against every known relic reward | `Recognition.swift` (`Matcher`) |
| Show | Draws a transparent, click-through overlay over the game window | `Overlay.swift` |
| Data | Loads, caches and refreshes prices and relic tables | `DataStore.swift` |

Price data is cached in `~/Library/Application Support/RelicLens/`. The last screenshot and the text read from it are saved to a `debug` folder next to the app, for troubleshooting.

---

## Data sources

- **Prices and relic tables:** the public [WFInfo](https://github.com/WFCD/WFinfo) data feeds hosted by [Warframe Community Developers](https://github.com/WFCD) (`api.warframestat.us/wfinfo/prices` and `/wfinfo/filtered_items`). Prices are averages from [warframe.market](https://warframe.market).
- **Relic drop chances:** the standard per-item chances for each refinement level (for example, Radiant: rare 10%, each uncommon 20%, each common 16.67%).

Market prices are averages and can be manipulated on low-volume items. Check live orders before a big trade.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| "EE.log not found" | Launch Warframe at least once in CrossOver, then open **Settings → Find EE.log again**. |
| Nothing happens on the reward screen | Check that Screen Recording is allowed (Settings tab), then press **Control-Option-R**. |
| Overlay doesn't appear over the game | Switch Warframe to borderless windowed mode. |
| Wrong or missing items | Open the **Last scan** tab and click **Show debug files**. Attach `last_scan.png` and `last_scan.txt` to an issue. |
| Prices say "couldn't download" | Check your internet connection. The last downloaded prices are used until the download works again. |

---

## Roadmap

- [ ] Test on more resolutions and UI scales
- [ ] Ducat-value mode, to pick the highest ducats for Baro trades
- [ ] Owned-count tracking (entered manually, or read from screenshots of your inventory)
- [ ] Signed, notarised download
- [ ] Support for non-English game languages

Contributions are welcome. Open an issue or a pull request.

---

## License

Copyright © 2026 **Aprexer**

RelicLens is free software, released under the **[GNU General Public License v3.0](LICENSE)**. You can use, study, share and modify it. If you distribute it or a modified version, you must keep it open source under the same license and keep this copyright notice.

Warframe and all related names are trademarks of Digital Extremes Ltd. RelicLens is an unofficial, fan-made project and isn't affiliated with Digital Extremes, warframe.market, Overwolf, AlecaFrame or WFInfo.
