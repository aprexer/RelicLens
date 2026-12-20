// Plain-Swift test runner for RelicLens (no XCTest required, works with Command Line Tools).

import Foundation
import CoreGraphics

final class TestSuite {
    static let shared = TestSuite()
    private(set) var passed = 0
    private(set) var failed = 0
    private var currentGroup = ""

    func group(_ name: String, _ body: () async throws -> Void) async {
        currentGroup = name
        print("== \(name)")
        do {
            try await body()
        } catch {
            failed += 1
            print("  ✗ FAIL [\(name)] threw unexpected error: \(error)")
        }
    }

    func check(_ condition: @autoclosure () -> Bool, _ message: String,
               file: String = #fileID, line: Int = #line) {
        if condition() {
            passed += 1
        } else {
            failed += 1
            print("  ✗ FAIL [\(currentGroup)] \(message) (\(file):\(line))")
        }
    }

    func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String,
                                  file: String = #fileID, line: Int = #line) {
        if actual == expected {
            passed += 1
        } else {
            failed += 1
            print("  ✗ FAIL [\(currentGroup)] \(message): got \(actual), expected \(expected) (\(file):\(line))")
        }
    }

    func checkApprox(_ actual: Double, _ expected: Double, tol: Double = 0.01, _ message: String,
                     file: String = #fileID, line: Int = #line) {
        if abs(actual - expected) <= tol {
            passed += 1
        } else {
            failed += 1
            print("  ✗ FAIL [\(currentGroup)] \(message): got \(actual), expected \(expected) ± \(tol) (\(file):\(line))")
        }
    }
}

@main
struct RelicLensTestMain {
    static func main() async {
        let online = CommandLine.arguments.contains("--online")
        let t = TestSuite.shared

        await runRecognitionTests(t)
        await runUpdaterTests(t)
        await runDataStoreTests(t)
        await runPhaseTests(t)
        await runReviewFixTests(t)
        await runRelicPlannerTests(t)
        await runParityTests(t)
        await runRelicOddsFixTests(t)
        if online {
            await runOnlineTests(t)
        }

        print("----------------------------------------")
        print("Passed: \(t.passed)  Failed: \(t.failed)")
        if t.failed > 0 {
            exit(1)
        }
    }
}

func runRecognitionTests(_ t: TestSuite) async {
    await t.group("RelicMatcher") {
        let ids: Set<String> = [
            "Lith S1", "Lith S18", "Lith O1", "Lith K12", "Meso B5",
            "Neo Z10", "Axi A1", "Vanguard C1", "Vanguard P1",
            "Requiem I", "Requiem III", "Requiem IV", "Requiem Eterna"
        ]

        // Split code S1 8 -> S18 (not S1)
        let l1 = OCRLine(text: "Lith S1 8 Relic", rect: CGRect(x: 0.43, y: 0.69, width: 0.1, height: 0.02))
        t.checkEqual(RelicMatcher.match(lines: [l1], relicIDs: ids).first?.relicID, "Lith S18", "Split code S1 8")

        // Digit/letter swap 01 -> O1
        let l2 = OCRLine(text: "Lith 01 Relic", rect: CGRect(x: 0.32, y: 0.48, width: 0.1, height: 0.02))
        t.checkEqual(RelicMatcher.match(lines: [l2], relicIDs: ids).first?.relicID, "Lith O1", "01 -> O1 swap")

        // Vanguard era + Radiant refinement
        let l3 = OCRLine(text: "Vanguard C1 Relic [Radiant]", rect: CGRect(x: 0.21, y: 0.28, width: 0.1, height: 0.02))
        let h3 = RelicMatcher.match(lines: [l3], relicIDs: ids).first
        t.checkEqual(h3?.relicID, "Vanguard C1", "Vanguard era")
        t.checkEqual(h3?.refinement, .radiant, "Inline Radiant refinement")

        // Requiem Roman numerals (with 1/L OCR swap) and Requiem Eterna
        let l4 = OCRLine(text: "Requiem 1L1 Relic", rect: CGRect(x: 0.1, y: 0.3, width: 0.1, height: 0.02))
        t.checkEqual(RelicMatcher.match(lines: [l4], relicIDs: ids).first?.relicID, "Requiem III", "Requiem 1L1 -> III")
        let l5 = OCRLine(text: "Requiem Eterna Relic", rect: CGRect(x: 0.2, y: 0.3, width: 0.1, height: 0.02))
        t.checkEqual(RelicMatcher.match(lines: [l5], relicIDs: ids).first?.relicID, "Requiem Eterna", "Requiem Eterna")

        // Localized probe words & refinement
        t.check(RelicMatcher.containsProbeKeyword("Relique Lith K12"), "French probe keyword")
        t.check(RelicMatcher.containsProbeKeyword("Relikt: Axi A1"), "German probe keyword")
        let l6 = OCRLine(text: "Relikt Axi A1 [Strahlend]", rect: CGRect(x: 0.3, y: 0.3, width: 0.1, height: 0.02))
        t.checkEqual(RelicMatcher.match(lines: [l6], relicIDs: ids).first?.refinement, .radiant, "German Strahlend -> radiant")
    }

    await t.group("Matcher (rewards, Unicode & ultrawide)") {
        let items: [String: RewardItem] = [
            "Nikana Prime Blueprint": RewardItem(name: "Nikana Prime Blueprint", plat: 25, volume: 40, ducats: 45, vaulted: true),
            "Ash Prime Systems Blueprint": RewardItem(name: "Ash Prime Systems Blueprint", plat: 12, volume: 20, ducats: 65, vaulted: true),
            "Forma Blueprint": RewardItem(name: "Forma Blueprint", plat: 0, volume: 0, ducats: nil, vaulted: false)
        ]
        var index = items.keys.map { IndexEntry(norm: Matcher.norm($0), name: $0) }
        // Localized alias (German) pointing to canonical English item
        index.append(IndexEntry(norm: Matcher.norm("Ash Prime: Systeme Blaupause"), name: "Ash Prime Systems Blueprint"))

        // OCR digit/letter noise + stacked lines
        let lines = [
            OCRLine(text: "N1kana Pr1me", rect: CGRect(x: 0.25, y: 0.40, width: 0.12, height: 0.025)),
            OCRLine(text: "8luepr1nt", rect: CGRect(x: 0.25, y: 0.43, width: 0.10, height: 0.025)),
            OCRLine(text: "Ash Prime: Systeme", rect: CGRect(x: 0.55, y: 0.40, width: 0.14, height: 0.025)),
            OCRLine(text: "Blaupause", rect: CGRect(x: 0.55, y: 0.43, width: 0.10, height: 0.025))
        ]
        let m = Matcher.match(lines: lines, index: index, items: items)
        t.checkEqual(m.count, 2, "Two reward columns matched (English noisy + German alias)")
        t.checkEqual(m.first?.item.name, "Nikana Prime Blueprint", "First column Nikana")
        t.checkEqual(m.last?.item.name, "Ash Prime Systems Blueprint", "Second column localized German -> canonical")

        // Ultrawide 32:9 (aspect 3.55) narrower columns shouldn't merge
        let uwLines = [
            OCRLine(text: "Forma Blueprint", rect: CGRect(x: 0.42, y: 0.42, width: 0.04, height: 0.02)),
            OCRLine(text: "Nikana Prime Blueprint", rect: CGRect(x: 0.45, y: 0.42, width: 0.04, height: 0.02))
        ]
        let uwMatches = Matcher.match(lines: uwLines, index: index, items: items, aspectRatio: 3.55)
        t.checkEqual(uwMatches.count, 2, "32:9 ultrawide columns stay distinct")
    }

    await t.group("Inventory, Currency, Picked Reward, Trade & Riven Matchers") {
        let names = ["Ash Prime Systems Blueprint", "Ash Prime Systems", "Nikana Prime Hilt", "Braton Prime Barrel"]
        let idx = names.map { IndexEntry(norm: Matcher.norm($0), name: $0) }

        // Inventory grid with ×13 and x6 badges + MASTERED badge
        let gridLines = [
            OCRLine(text: "×13", rect: CGRect(x: 0.39, y: 0.17, width: 0.03, height: 0.02)),
            OCRLine(text: "Ash Prime Systems", rect: CGRect(x: 0.41, y: 0.27, width: 0.08, height: 0.02)),
            OCRLine(text: "Blueprint", rect: CGRect(x: 0.41, y: 0.295, width: 0.06, height: 0.02)),
            OCRLine(text: "x6", rect: CGRect(x: 0.16, y: 0.78, width: 0.02, height: 0.02)),
            OCRLine(text: "Nikana Prime Hilt", rect: CGRect(x: 0.18, y: 0.86, width: 0.08, height: 0.02)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.18, y: 0.885, width: 0.06, height: 0.018)),
            OCRLine(text: "Braton Prime Barrel", rect: CGRect(x: 0.52, y: 0.48, width: 0.08, height: 0.02))
        ]
        let scanned = InventoryMatcher.matchGrid(lines: gridLines, index: idx)
        t.checkEqual(scanned.count, 3, "3 grid tiles matched")
        t.checkEqual(scanned.first(where: { $0.name == "Ash Prime Systems Blueprint" })?.count, 13, "×13 badge paired")
        let nikana = scanned.first(where: { $0.name == "Nikana Prime Hilt" })
        t.checkEqual(nikana?.count, 6, "x6 badge paired")
        t.checkEqual(nikana?.isMastered, true, "MASTERED badge paired")
        t.checkEqual(scanned.first(where: { $0.name == "Braton Prime Barrel" })?.count, 1, "Unbadged tile defaults to 1")

        // Top-right currency bar (from real last_scan.txt format)
        let hudLines = [
            OCRLine(text: "T 9,328,825", rect: CGRect(x: 0.79, y: 0.05, width: 0.06, height: 0.02)),
            OCRLine(text: "+ 791", rect: CGRect(x: 0.84, y: 0.04, width: 0.04, height: 0.02)),
            OCRLine(text: "€ 285 / 1,350", rect: CGRect(x: 0.91, y: 0.04, width: 0.06, height: 0.02))
        ]
        let cur = CurrencyMatcher.parse(lines: hudLines)
        t.checkEqual(cur?.credits, 9_328_825, "Credits parsed")
        t.checkEqual(cur?.platinum, 791, "Platinum parsed while ignoring Void Traces")

        // RewardPickMatcher with player IGN
        let r1 = RewardMatch(item: RewardItem(name: "Forma Blueprint", plat: 0, volume: 0, ducats: nil, vaulted: false),
                             rect: CGRect(x: 0.25, y: 0.42, width: 0.1, height: 0.04), score: 1)
        let r2 = RewardMatch(item: RewardItem(name: "Nikana Prime Hilt", plat: 20, volume: 10, ducats: 100, vaulted: true),
                             rect: CGRect(x: 0.55, y: 0.42, width: 0.1, height: 0.04), score: 1)
        let pickLines = [
            OCRLine(text: "Aprexer", rect: CGRect(x: 0.56, y: 0.22, width: 0.06, height: 0.02))
        ]
        let picked = RewardPickMatcher.detectPicked(lines: pickLines, matches: [r1, r2], playerIGN: "Aprexer")
        t.checkEqual(picked?.item.name, "Nikana Prime Hilt", "Picked reward matched via player IGN column")

        // TradeScreenMatcher
        let tradeLines = [
            OCRLine(text: "TRADING WITH TennoTrader", rect: CGRect(x: 0.40, y: 0.08, width: 0.2, height: 0.03)),
            OCRLine(text: "Nikana Prime Hilt", rect: CGRect(x: 0.25, y: 0.28, width: 0.12, height: 0.025)),
            OCRLine(text: "45 Platinum", rect: CGRect(x: 0.25, y: 0.65, width: 0.10, height: 0.025)),
            OCRLine(text: "ACCEPT TRADE", rect: CGRect(x: 0.45, y: 0.85, width: 0.12, height: 0.03))
        ]
        let tr = TradeScreenMatcher.detect(lines: tradeLines, index: idx)
        t.checkEqual(tr?.partner, "TENNOTRADER", "Trade partner extracted")
        t.checkEqual(tr?.itemsOffered, ["Nikana Prime Hilt"], "Offered item extracted")
        t.checkEqual(tr?.platReceived, 45, "Received platinum extracted")
        t.checkEqual(tr?.isConfirmationPrompt, true, "Confirmation prompt detected")

        // RivenMatcher (reroll side-by-side)
        let weapons = [RivenWeaponRef(name: "Torid", slug: "torid", disposition: 1.3, rivenType: "rifle")]
        let attrs = [
            RivenAttrRef(name: "Critical Chance", slug: "critical_chance", prefix: "Crita", suffix: "Cron", positiveIsNegative: false),
            RivenAttrRef(name: "Critical Damage", slug: "critical_damage", prefix: "Acri", suffix: "Tis", positiveIsNegative: false),
            RivenAttrRef(name: "Zoom", slug: "zoom", prefix: "Hera", suffix: "Lis", positiveIsNegative: false),
            RivenAttrRef(name: "Weapon Recoil", slug: "recoil", prefix: "Zeti", suffix: "Mag", positiveIsNegative: true)
        ]
        let rivenLines = [
            OCRLine(text: "Torid Crita-acritis", rect: CGRect(x: 0.35, y: 0.15, width: 0.3, height: 0.03)),
            OCRLine(text: "+120.5% Critical Chance", rect: CGRect(x: 0.22, y: 0.38, width: 0.18, height: 0.025)),
            OCRLine(text: "+95.0% Critical Damage", rect: CGRect(x: 0.22, y: 0.42, width: 0.18, height: 0.025)),
            OCRLine(text: "+185.4% Critical Chance", rect: CGRect(x: 0.65, y: 0.38, width: 0.18, height: 0.025)),
            OCRLine(text: "+142.2% Critical Damage", rect: CGRect(x: 0.65, y: 0.42, width: 0.18, height: 0.025)),
            OCRLine(text: "-41.2% Zoom", rect: CGRect(x: 0.65, y: 0.46, width: 0.15, height: 0.025)),
            OCRLine(text: "MR 14", rect: CGRect(x: 0.42, y: 0.72, width: 0.06, height: 0.02)),
            OCRLine(text: "↻ 8", rect: CGRect(x: 0.54, y: 0.72, width: 0.05, height: 0.02))
        ]
        let rv = RivenMatcher.parse(lines: rivenLines, weapons: weapons, attributes: attrs)
        t.checkEqual(rv?.primary.weaponSlug, "torid", "Riven weapon matched")
        t.checkEqual(rv?.primary.stats.count, 2, "Left old roll stats parsed")
        t.checkEqual(rv?.rerollCandidate?.stats.count, 3, "Right new roll stats parsed")
        t.checkEqual(rv?.rerollCandidate?.stats.last?.isNegative, true, "Negative Zoom flagged as curse")
        t.checkEqual(rv?.primary.masteryRank, 14, "Mastery rank parsed")
        t.checkEqual(rv?.primary.rerolls, 8, "Reroll count parsed")
    }
}

func runUpdaterTests(_ t: TestSuite) async {
    await t.group("Updater (Version & Info.plist checks)") {
        t.check(Version.isNewer("1.5", than: "1.4"), "1.5 > 1.4")
        t.check(Version.isNewer("v1.10", than: "1.9"), "1.10 > 1.9 (numbers, not text)")
        t.check(Version.isNewer("v1.4.1", than: "1.4"), "v1.4.1 > 1.4")
        t.check(!Version.isNewer("1.4", than: "1.4.0"), "1.4 == 1.4.0")
        t.check(!Version.isNewer("invalid", than: "1.4"), "Invalid version rejected")

        let validPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>com.ben.reliclens</string>
            <key>CFBundleShortVersionString</key><string>1.5</string>
        </dict></plist>
        """.data(using: .utf8)!

        t.check((try? UpdateInstaller.checkInfoPlist(validPlist, expectedVersion: "1.5", tag: "v1.5")) != nil,
                "Matching Info.plist accepted")
        t.check((try? UpdateInstaller.checkInfoPlist(validPlist, expectedVersion: "1.6", tag: "v1.6")) == nil,
                "Mismatched version rejected")
    }
}

@MainActor
func runDataStoreTests(_ t: TestSuite) async {
    await t.group("DataStore (canonical names, EV, radshare & pick modes)") {
        t.checkEqual(DataStore.canonical("Ash Prime Systems", "Warframes"), "Ash Prime Systems Blueprint", "Warframe Systems appends Blueprint")
        t.checkEqual(DataStore.canonical("Odonata Prime Wings", "Archwing"), "Odonata Prime Wings Blueprint", "Archwing Wings appends Blueprint")
        t.checkEqual(DataStore.canonical("Nikana Prime Blade", "Melee"), "Nikana Prime Blade", "Weapon blade stays unchanged")

        let store = DataStore()
        let samplePrices = """
        [
          {"name": "Ash Prime Systems Blueprint", "custom_avg": "40", "today_vol": "10", "yesterday_vol": "12"},
          {"name": "Nikana Prime Blade", "custom_avg": "20", "today_vol": "8", "yesterday_vol": "7"},
          {"name": "Braton Prime Barrel", "custom_avg": "2", "today_vol": "15", "yesterday_vol": "15"},
          {"name": "Paris Prime Lower Limb", "custom_avg": "1", "today_vol": "20", "yesterday_vol": "20"},
          {"name": "Lex Prime Barrel", "custom_avg": "1", "today_vol": "10", "yesterday_vol": "10"},
          {"name": "Bronco Prime Receiver", "custom_avg": "1", "today_vol": "5", "yesterday_vol": "5"},
          {"name": "Axi A1 Relic", "custom_avg": "8", "today_vol": "4", "yesterday_vol": "4"}
        ]
        """.data(using: .utf8)!
        let sampleFiltered = """
        {
          "eqmt": {
            "Ash Prime": {
              "type": "Warframes", "vaulted": true,
              "parts": {
                "Ash Prime Systems": {"count": 1, "ducats": 65, "vaulted": true}
              }
            },
            "Weapons": {
              "type": "Melee", "vaulted": false,
              "parts": {
                "Nikana Prime Blade": {"count": 1, "ducats": 100, "vaulted": true},
                "Braton Prime Barrel": {"count": 1, "ducats": 15, "vaulted": false},
                "Paris Prime Lower Limb": {"count": 1, "ducats": 15, "vaulted": false},
                "Lex Prime Barrel": {"count": 1, "ducats": 15, "vaulted": false},
                "Bronco Prime Receiver": {"count": 1, "ducats": 15, "vaulted": false}
              }
            }
          },
          "ignored_items": {"Forma Blueprint": {}},
          "relics": {
            "Axi": {
              "A1": {
                "vaulted": true,
                "rare1": "Ash Prime Systems",
                "uncommon1": "Nikana Prime Blade",
                "uncommon2": "Braton Prime Barrel",
                "common1": "Paris Prime Lower Limb",
                "common2": "Lex Prime Barrel",
                "common3": "Bronco Prime Receiver"
              }
            },
            "Lith": {
              "B1": {
                "vaulted": false,
                "rare1": "Braton Prime Barrel",
                "uncommon1": "Braton Prime Barrel",
                "uncommon2": "Braton Prime Barrel",
                "common1": "Paris Prime Lower Limb",
                "common2": "Lex Prime Barrel",
                "common3": "Bronco Prime Receiver"
              }
            }
          }
        }
        """.data(using: .utf8)!

        store.loadForTesting(prices: samplePrices, filtered: sampleFiltered)
        t.checkEqual(store.relics.count, 2, "2 relics loaded")
        if let axi = store.relicByID["Axi A1"] {
            // Radiant EV: 0.10*40 + 0.20*20 + 0.20*2 + 3*0.1667*1 = 4 + 4 + 0.4 + 0.5001 = 8.9001
            t.checkApprox(store.ev(axi, .radiant), 8.90, tol: 0.02, "Axi A1 Radiant EV")
            t.check(store.evShare(axi, .radiant) > store.ev(axi, .radiant), "4p Radshare EV > solo Radiant EV")
        }

        let hits = [
            RelicHit(relicID: "Axi A1", refinement: .intact, rect: CGRect(x: 0.15, y: 0.3, width: 0.1, height: 0.02)),
            RelicHit(relicID: "Lith B1", refinement: .intact, rect: CGRect(x: 0.30, y: 0.3, width: 0.1, height: 0.02))
        ]
        let cheapProtected = store.layout(hits: hits, mode: .cheap, protectVaulted: true)
        t.checkEqual(cheapProtected.grid.first(where: { $0.isPick })?.name, "Lith B1", "Cheap run recommends non-vaulted Lith B1")
        let bestCrack = store.layout(hits: hits, mode: .best, protectVaulted: true)
        t.checkEqual(bestCrack.grid.first(where: { $0.isPick })?.name, "Axi A1", "Best crack recommends valuable Axi A1")
    }
}

@MainActor
func runPhaseTests(_ t: TestSuite) async {
    let tmpBase = FileManager.default.temporaryDirectory.appendingPathComponent("rl-tests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmpBase, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpBase) }

    await t.group("Phase 1: Ducat mode & Where-to-farm drop parser") {
        let slimJSON = """
        [
          {"place": "Lua/Apollo (<b>Disruption</b>), Rotation B", "item": "Axi A1 Relic", "rarity": "Uncommon", "chance": 14.29},
          {"place": "Elite Sanctuary Onslaught, Rotation B", "item": "Axi A1 Relic (Radiant)", "rarity": "Rare", "chance": 9.09},
          {"place": "Kuva Flood", "item": "Requiem Eterna Relic", "rarity": "Common", "chance": 100}
        ]
        """.data(using: .utf8)!
        let drops = DropTableParser.parseSlimJSON(slimJSON)
        t.checkEqual(drops["Axi A1"]?.count, 2, "2 farm sources for Axi A1")
        t.checkEqual(drops["Axi A1"]?.first?.place, "Lua/Apollo (Disruption), Rotation B", "HTML tags stripped and sorted by chance")
        t.checkEqual(drops["Axi A1"]?.last?.refinement, "Radiant", "Pre-refined Radiant tag preserved")
        t.checkEqual(drops["Requiem Eterna"]?.first?.chance, 100, "Requiem Eterna parsed")

        let m1 = RewardMatch(item: RewardItem(name: "Low Plat High Ducat", plat: 4, volume: 10, ducats: 100, vaulted: false),
                             rect: .zero, score: 1)
        let m2 = RewardMatch(item: RewardItem(name: "High Plat Low Ducat", plat: 35, volume: 10, ducats: 45, vaulted: true),
                             rect: .zero, score: 1)
        t.checkEqual(DataStore.bestRewardID(matches: [m1, m2], mode: .best), m2.id, "Plat mode picks 35p item")
        t.checkEqual(DataStore.bestRewardID(matches: [m1, m2], mode: .ducats), m1.id, "Ducat mode picks 100-ducat item")
    }

    await t.group("Phase 1 & 3: MarketParser, PKCE, Keychain mock & Price Alerts") {
        // Token cleaning
        t.checkEqual(MarketParser.cleanPastedToken("Bearer eyJhbGciOiJIUzI1NiJ9.abc; Path=/"), "eyJhbGciOiJIUzI1NiJ9.abc", "Strips Bearer and cookie attributes")

        // PKCE RFC 7636 S256 deterministic vector
        let sampleVerifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        t.checkEqual(OAuthPKCE.challenge(forVerifier: sampleVerifier), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "RFC 7636 S256 vector matches")
        let ch = OAuthPKCE.generate()
        let authURL = OAuthPKCE.authorizeURL(clientID: "reliclens-test", redirectURI: MarketStore.redirectURI, challenge: ch)
        t.check(authURL?.absoluteString.contains("code_challenge_method=S256") == true, "OAuth URL includes PKCE S256")

        // Top orders JSON parsing + whisper generation
        let topJSON = """
        {
          "apiVersion": "0.25.0",
          "data": {
            "sell": [
              {"id": "s2", "type": "sell", "platinum": 45, "quantity": 1, "perTrade": 1, "user": {"ingameName": "SellerB", "status": "online", "reputation": 5}},
              {"id": "s1", "type": "sell", "platinum": 40, "quantity": 2, "perTrade": 1, "user": {"ingameName": "SellerA", "status": "ingame", "reputation": 12}}
            ],
            "buy": [
              {"id": "b1", "type": "buy", "platinum": 32, "quantity": 1, "perTrade": 1, "user": {"ingameName": "BuyerA", "status": "ingame", "reputation": 8}}
            ]
          },
          "error": null
        }
        """.data(using: .utf8)!
        let top = try MarketParser.parseTopOrders(topJSON, slug: "nikana_prime_set")
        t.checkEqual(top.sell.first?.platinum, 40, "Lowest sell sorted first")
        t.checkEqual(top.buy.first?.platinum, 32, "Highest buy sorted first")
        t.checkEqual(top.sell.first?.whisperText(itemName: "Nikana Prime Set"),
                     "/w SellerA Hi! I want to buy: \"Nikana Prime Set\" for 40 platinum. (warframe.market)",
                     "Whisper format matches warframe.market standard")

        // AlertStore arm -> trigger -> no spam -> re-arm -> trigger
        var notifications: [String] = []
        let alerts = AlertStore(fileURL: tmpBase.appendingPathComponent("alerts.json")) { _, _, body in
            notifications.append(body)
        }
        alerts.add(itemName: "Nikana Prime Set", targetPlat: 50, direction: .atLeast)
        t.checkEqual(alerts.evaluate(priceMap: ["Nikana Prime Set": (45, 10)]).count, 0, "Below threshold doesn't fire")
        t.checkEqual(alerts.evaluate(priceMap: ["Nikana Prime Set": (55, 10)]).count, 1, "Crossing threshold fires once")
        t.checkEqual(alerts.evaluate(priceMap: ["Nikana Prime Set": (60, 10)]).count, 0, "Stays disarmed while still above threshold")
        t.checkEqual(alerts.evaluate(priceMap: ["Nikana Prime Set": (48, 10)]).count, 0, "Dropping below threshold re-arms silently")
        t.checkEqual(alerts.evaluate(priceMap: ["Nikana Prime Set": (52, 10)]).count, 1, "Crossing again fires after re-arm")
        t.checkEqual(notifications.count, 2, "Exactly 2 notifications sent")
    }

    await t.group("Phase 2: InventoryStore, page merge & Prime Set Manager (dual-part counts)") {
        let store = DataStore()
        let prices = """
        [
          {"name": "Akstiletto Prime Set", "custom_avg": "90", "today_vol": "5", "yesterday_vol": "5"},
          {"name": "Akstiletto Prime Blueprint", "custom_avg": "35", "today_vol": "5", "yesterday_vol": "5"},
          {"name": "Akstiletto Prime Barrel", "custom_avg": "10", "today_vol": "5", "yesterday_vol": "5"},
          {"name": "Akstiletto Prime Receiver", "custom_avg": "10", "today_vol": "5", "yesterday_vol": "5"},
          {"name": "Akstiletto Prime Link", "custom_avg": "8", "today_vol": "5", "yesterday_vol": "5"}
        ]
        """.data(using: .utf8)!
        let filtered = """
        {
          "eqmt": {
            "Akstiletto Prime": {
              "type": "Secondary", "vaulted": true,
              "parts": {
                "Akstiletto Prime Blueprint": {"count": 1, "ducats": 100, "vaulted": true},
                "Akstiletto Prime Barrel": {"count": 2, "ducats": 45, "vaulted": true},
                "Akstiletto Prime Receiver": {"count": 2, "ducats": 15, "vaulted": true},
                "Akstiletto Prime Link": {"count": 1, "ducats": 45, "vaulted": true}
              }
            }
          },
          "relics": {}
        }
        """.data(using: .utf8)!
        store.loadForTesting(prices: prices, filtered: filtered)

        let inv = InventoryStore(directory: tmpBase)
        let page1 = [
            ScannedGridItem(name: "Akstiletto Prime Blueprint", count: 1, isMastered: false, rect: .zero, score: 1),
            ScannedGridItem(name: "Akstiletto Prime Barrel", count: 2, isMastered: false, rect: .zero, score: 1),
            ScannedGridItem(name: "Akstiletto Prime Receiver", count: 1, isMastered: false, rect: .zero, score: 1)
        ]
        inv.applyScannedPage(page1, replaceExisting: true)
        // Re-scanning the same page shouldn't double-count stack badges
        inv.applyScannedPage(page1, replaceExisting: false)
        t.checkEqual(inv.ownedCount(for: "Akstiletto Prime Barrel"), 2, "Merge doesn't double-count overlapping scroll rows")

        let prog1 = inv.allSetProgress(using: store).first!
        t.checkEqual(prog1.completeSetsCount, 0, "Incomplete because 1/2 Receiver and 0/1 Link")
        t.checkEqual(prog1.ownedUnitsTowardNext, 4, "4 of 6 required part units owned")
        t.checkEqual(inv.setHint(for: "Akstiletto Prime Link", using: store), "NEED (4/6 SET)", "Reward card set hint shows 4/6")

        // Complete the set and verify Set vs Parts recommendation (90p set vs 35 + 2*10 + 2*10 + 8 = 83p parts -> +7p as Set)
        inv.setCount(2, for: "Akstiletto Prime Receiver")
        inv.setCount(1, for: "Akstiletto Prime Link")
        let prog2 = inv.allSetProgress(using: store).first!
        t.checkEqual(prog2.completeSetsCount, 1, "1 complete dual-part set")
        t.checkApprox(prog2.partsPlatSum, 83.0, "Parts sum includes 2x Barrel and 2x Receiver")
        t.check(prog2.sellAdvice.contains("Sell as Set"), "Recommends selling as Set (+7p)")

        // CSV round-trip
        let csv = inv.exportCSV(using: store)
        let inv2 = InventoryStore(directory: tmpBase.appendingPathComponent("csv-test"))
        t.checkEqual(inv2.importCSV(csv, replaceExisting: true), 4, "CSV round-trip imports all 4 items")
        t.checkEqual(inv2.ownedCount(for: "Akstiletto Prime Barrel"), 2, "CSV preserves count")
    }

    await t.group("Phase 4: TradeStore analytics, currency deduplication & confirm-to-update queue") {
        let trStore = TradeStore(directory: tmpBase.appendingPathComponent("trades-test"))
        let myOrders = [
            MyMarketOrder(id: "ord-1", itemId: "item-1", itemName: "Nikana Prime Set", itemSlug: "nikana_prime_set",
                          type: "sell", platinum: 45, quantity: 2, perTrade: 1, visible: true, rank: nil, subtype: nil, updatedAt: "")
        ]
        trStore.recordTrade(partner: "BuyerOne", itemsGiven: ["Nikana Prime Set"], platGiven: 0,
                            itemsReceived: [], platReceived: 45, activeOrders: myOrders)
        trStore.recordTrade(partner: "SellerTwo", itemsGiven: [], platGiven: 15,
                            itemsReceived: ["Ash Prime Systems Blueprint"], platReceived: 0, activeOrders: myOrders)

        t.checkEqual(trStore.pendingConfirmations.count, 1, "Matching sale queued for user confirmation (never auto-mutated)")
        t.checkEqual(trStore.pendingConfirmations.first?.orderID, "ord-1", "Matched active warframe.market order")

        let stats = trStore.analytics()
        t.checkEqual(stats.netPlatAllTime, 30, "Net plat = +45 - 15 = +30")
        t.checkEqual(stats.salesCount, 1, "1 sale counted")
        t.checkEqual(stats.purchasesCount, 1, "1 purchase counted")

        trStore.recordCurrency(CurrencyReading(credits: 1_000_000, platinum: 500))
        trStore.recordCurrency(CurrencyReading(credits: 1_000_000, platinum: 500)) // duplicate
        trStore.recordCurrency(CurrencyReading(credits: 990_000, platinum: 545))
        t.checkEqual(trStore.currencyHistory.count, 2, "Unchanged currency readings deduplicated")
    }

    await t.group("Phase 5: RivenGrader, reroll comparison & auction valuation") {
        let torid = RivenWeaponRef(name: "Torid", slug: "torid", disposition: 1.30, rivenType: "rifle")
        let attrs = [
            RivenAttrRef(name: "Critical Chance", slug: "critical_chance", prefix: "Crita", suffix: "Cron", positiveIsNegative: false),
            RivenAttrRef(name: "Critical Damage", slug: "critical_damage", prefix: "Acri", suffix: "Tis", positiveIsNegative: false),
            RivenAttrRef(name: "Multishot", slug: "multishot", prefix: "Sati", suffix: "Can", positiveIsNegative: false),
            RivenAttrRef(name: "Zoom", slug: "zoom", prefix: "Hera", suffix: "Lis", positiveIsNegative: false),
            RivenAttrRef(name: "Magazine Capacity", slug: "magazine_capacity", prefix: "Arma", suffix: "Tin", positiveIsNegative: false)
        ]
        let trashRoll = ParsedRivenCard(weaponName: "Torid", weaponSlug: "torid", rivenName: nil, stats: [
            ParsedRivenStat(value: 55, rawText: "+55% Magazine Capacity", attributeSlug: "magazine_capacity", isNegative: false),
            ParsedRivenStat(value: -90, rawText: "-90% Critical Damage", attributeSlug: "critical_damage", isNegative: true)
        ], masteryRank: 12, rerolls: 1)
        let godRoll = ParsedRivenCard(weaponName: "Torid", weaponSlug: "torid", rivenName: nil, stats: [
            ParsedRivenStat(value: 195, rawText: "+195% Critical Chance", attributeSlug: "critical_chance", isNegative: false),
            ParsedRivenStat(value: 155, rawText: "+155% Critical Damage", attributeSlug: "critical_damage", isNegative: false),
            ParsedRivenStat(value: 112, rawText: "+112% Multishot", attributeSlug: "multishot", isNegative: false),
            ParsedRivenStat(value: -48, rawText: "-48% Zoom", attributeSlug: "zoom", isNegative: true)
        ], masteryRank: 12, rerolls: 2)

        let gTrash = RivenGrader.grade(card: trashRoll, weapon: torid, attributes: attrs)
        let gGod = RivenGrader.grade(card: godRoll, weapon: torid, attributes: attrs)
        t.checkEqual(gGod.overallGrade, "S", "CC+CD+MS-Zoom graded S")
        t.check(gGod.overallScore > gTrash.overallScore + 50, "God roll scores far above harmful-curse roll")
        t.check(RivenGrader.compareReroll(current: gTrash, candidate: gGod).contains("Take NEW roll"), "Reroll comparator recommends S roll")

        let auctionsJSON = """
        {
          "payload": {
            "auctions": [
              {
                "id": "a1", "buyout_price": 450, "starting_price": 450, "visible": true, "closed": false,
                "owner": {"ingame_name": "RivenSeller1", "status": "ingame"},
                "item": {"weapon_url_name": "torid", "name": "bola-loctitis", "mastery_level": 10, "mod_rank": 0, "re_rolls": 0,
                         "attributes": [{"url_name": "magazine_capacity", "value": 45, "positive": true}, {"url_name": "zoom", "value": 50, "positive": true}]}
              },
              {
                "id": "a2", "buyout_price": 1800, "starting_price": 1800, "visible": true, "closed": false,
                "owner": {"ingame_name": "RivenSeller2", "status": "online"},
                "item": {"weapon_url_name": "torid", "name": "crita-satitis", "mastery_level": 14, "mod_rank": 8, "re_rolls": 25,
                         "attributes": [{"url_name": "critical_chance", "value": 190, "positive": true},
                                        {"url_name": "critical_damage", "value": 150, "positive": true},
                                        {"url_name": "zoom", "value": -45, "positive": false}]}
              }
            ]
          }
        }
        """.data(using: .utf8)!
        let val = RivenGrader.parseAndScoreAuctions(auctionsJSON, weaponSlug: "torid",
                                                    targetPositives: ["critical_chance", "critical_damage"],
                                                    targetHasNegative: true)
        t.checkEqual(val.floorBuyout, 450, "Floor buyout is cheapest unrolled 450p")
        t.checkEqual(val.similarMedianPlat, 1800, "Similar CC+CD-curse median is 1800p")
    }

    await t.group("Phase 6: MasteryMath XP formulas & FoundryStore crafting readiness") {
        t.checkEqual(MasteryMath.xpRequired(forRank: 1), 2_500, "MR 1 = 2,500 XP")
        t.checkEqual(MasteryMath.xpRequired(forRank: 30), 2_250_000, "MR 30 = 2,250,000 XP")
        t.checkEqual(MasteryMath.xpRequired(forRank: 31), 2_397_500, "Legendary 1 = 2,397,500 XP")
        t.checkEqual(MasteryMath.rank(forXP: 2_400_000).label, "Legendary 1", "Rank label for 2.4M XP")

        let wfJSON = """
        [
          {
            "name": "Ash Prime",
            "masterable": true,
            "masteryReq": 0,
            "buildPrice": 25000,
            "components": [
              {"uniqueName": "/Lotus/Types/Recipes/WarframeRecipes/AshPrimeBlueprint", "itemCount": 1},
              {"uniqueName": "/Lotus/Types/Recipes/WarframeRecipes/AshPrimeSystemsComponent", "itemCount": 1},
              {"uniqueName": "/Lotus/Types/Items/MiscItems/OrokinCell", "itemCount": 1}
            ]
          },
          {
            "name": "Kuva Bramma",
            "masterable": true,
            "masteryReq": 15
          }
        ]
        """.data(using: .utf8)!
        let parsed = MasteryMath.parseCategoryJSON(wfJSON, categoryLabel: "Warframes")
        let ash = parsed.first { $0.name == "Ash Prime" }
        t.checkEqual(ash?.masteryXP, 6_000, "Warframe awards 6,000 Mastery XP")
        t.check(ash?.components.contains(where: { $0.name == "Ash Prime Systems Blueprint" }) == true, "Unique component path resolved to canonical Blueprint name")

        let weaponsParsed = MasteryMath.parseCategoryJSON(wfJSON, categoryLabel: "Primary")
        t.checkEqual(weaponsParsed.first(where: { $0.name == "Kuva Bramma" })?.masteryXP, 4_000, "Rank-40 Kuva weapon awards 4,000 Mastery XP")

        let foundry = FoundryStore(directory: tmpBase.appendingPathComponent("foundry-test"))
        let inv = InventoryStore(directory: tmpBase.appendingPathComponent("foundry-inv"))
        if let ash {
            t.check(!foundry.isReadyToCraft(ash, inventory: inv), "Not ready before parts owned")
            inv.setCount(1, for: "Ash Prime Blueprint")
            inv.setCount(1, for: "Ash Prime Systems Blueprint")
            t.check(foundry.isReadyToCraft(ash, inventory: inv), "Ready to craft once tracked Prime blueprints are owned")
        }
    }

    await t.group("AlecaFrame-style Missing Primes, Mastery Ease Advisor & Profile Sync") {
        // 1. Relic stack count pairing
        let relicLines = [
            OCRLine(text: "×13", rect: CGRect(x: 0.40, y: 0.17, width: 0.03, height: 0.02)),
            OCRLine(text: "Lith G6 Relic", rect: CGRect(x: 0.43, y: 0.28, width: 0.09, height: 0.02))
        ]
        let rHit = RelicMatcher.match(lines: relicLines, relicIDs: ["Lith G6"]).first
        t.checkEqual(rHit?.count, 13, "Relic stack badge ×13 paired to Lith G6")

        // 2. Non-Prime boss/mission drops from all.slim.json
        let slim = """
        [
          {"place": "Venus/Fossa (<b>Assassination</b>)", "item": "Rhino Chassis Blueprint", "rarity": "Common", "chance": 38.72},
          {"place": "Lua/Apollo (<b>Disruption</b>), Rotation B", "item": "Axi A1 Relic", "rarity": "Uncommon", "chance": 14.29}
        ]
        """.data(using: .utf8)!
        let allDrops = DropTableParser.parseAllDrops(slim)
        t.checkEqual(allDrops.equipment["Rhino"]?.first?.chance, 38.72, "Non-Prime Rhino boss drop indexed")

        // 3. Profile summary header & partial rank enrichment
        let hdrLines = [
            OCRLine(text: "MASTERY RANK 18", rect: CGRect(x: 0.2, y: 0.15, width: 0.2, height: 0.03)),
            OCRLine(text: "TOTAL MASTERY 842,500", rect: CGRect(x: 0.2, y: 0.22, width: 0.25, height: 0.03))
        ]
        let hdr = ProfileInspector.parseHeader(lines: hdrLines)
        t.checkEqual(hdr?.masteryRank, 18, "Profile header MR parsed")
        t.checkEqual(hdr?.totalMasteryXP, 842_500, "Profile header Total Mastery XP parsed")

        let partialGrid = [
            ScannedGridItem(name: "Soma", count: 1, isMastered: false, rect: CGRect(x: 0.21, y: 0.47, width: 0.08, height: 0.018), score: 1)
        ]
        let rankLines = [
            OCRLine(text: "RANK 18", rect: CGRect(x: 0.21, y: 0.49, width: 0.06, height: 0.018))
        ]
        let enriched = ProfileInspector.enrichProfileMastery(items: partialGrid, lines: rankLines, image: nil)
        t.checkEqual(enriched.first?.detectedRank, 18, "Partial RANK 18 directly below tile paired")
        t.checkEqual(enriched.first?.isMastered, false, "RANK 18 not marked fully mastered")

        // Real Show Profile → Equipment grid layout (MAX RANK vs adjacent grey tiles + short names)
        let profileNames = [
            "Acceltra", "Acceltra Prime", "Ack & Brunt", "Acrid",
            "Adarza Kavat", "Aegrit", "Aeolak", "Afentis",
            "Afentis Prime", "Afuris", "Afuris Prime", "Akarius",
            "Akarius Prime", "Akbolto", "Akbolto Prime", "Akbronco",
            "Bo", "Volt", "Soma"
        ]
        let profIdx = profileNames.map { IndexEntry(norm: Matcher.norm($0), name: $0) }
        let realProfileLines = [
            // Row 1: 4 MAX RANK + 4 grey
            OCRLine(text: "ACCELTRA", rect: CGRect(x: 0.04, y: 0.47, width: 0.06, height: 0.016)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.05, y: 0.49, width: 0.06, height: 0.016)),
            OCRLine(text: "ACCELTRA PRIME", rect: CGRect(x: 0.16, y: 0.47, width: 0.08, height: 0.016)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.16, y: 0.49, width: 0.06, height: 0.016)),
            OCRLine(text: "ACK & BRUNT", rect: CGRect(x: 0.27, y: 0.47, width: 0.08, height: 0.016)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.27, y: 0.49, width: 0.06, height: 0.016)),
            OCRLine(text: "ACRID", rect: CGRect(x: 0.37, y: 0.47, width: 0.06, height: 0.016)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.38, y: 0.49, width: 0.06, height: 0.016)),
            OCRLine(text: "ADARZA KAVAT", rect: CGRect(x: 0.50, y: 0.49, width: 0.08, height: 0.016)),
            OCRLine(text: "AEGRIT", rect: CGRect(x: 0.60, y: 0.49, width: 0.06, height: 0.016)),
            OCRLine(text: "AEOLAK", rect: CGRect(x: 0.72, y: 0.49, width: 0.06, height: 0.016)),
            OCRLine(text: "AFENTIS", rect: CGRect(x: 0.83, y: 0.49, width: 0.06, height: 0.016)),
            // Row 2: grey Afentis Prime directly below MAX RANK Acceltra, etc.
            OCRLine(text: "AFENTIS PRIME", rect: CGRect(x: 0.05, y: 0.65, width: 0.08, height: 0.016)),
            OCRLine(text: "AFURIS", rect: CGRect(x: 0.15, y: 0.63, width: 0.06, height: 0.016)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.16, y: 0.65, width: 0.06, height: 0.016)),
            OCRLine(text: "AFURIS PRIME", rect: CGRect(x: 0.27, y: 0.65, width: 0.08, height: 0.016)),
            OCRLine(text: "AKARIUS", rect: CGRect(x: 0.38, y: 0.63, width: 0.06, height: 0.016)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.39, y: 0.65, width: 0.06, height: 0.016)),
            OCRLine(text: "AKARIUS PRIME", rect: CGRect(x: 0.50, y: 0.65, width: 0.08, height: 0.016)),
            OCRLine(text: "AKBOLTO", rect: CGRect(x: 0.61, y: 0.65, width: 0.06, height: 0.016)),
            OCRLine(text: "AKBOLTO PRIME", rect: CGRect(x: 0.73, y: 0.63, width: 0.08, height: 0.016)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.73, y: 0.65, width: 0.06, height: 0.016)),
            OCRLine(text: "AKBRONCO", rect: CGRect(x: 0.84, y: 0.63, width: 0.06, height: 0.016)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.84, y: 0.65, width: 0.06, height: 0.016)),
            // Short 2–4 letter names: mastered Bo + grey Volt + noise "WYT"
            OCRLine(text: "BO", rect: CGRect(x: 0.05, y: 0.79, width: 0.03, height: 0.016)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.05, y: 0.81, width: 0.06, height: 0.016)),
            OCRLine(text: "VOLT", rect: CGRect(x: 0.16, y: 0.81, width: 0.04, height: 0.016)),
            OCRLine(text: "WYT", rect: CGRect(x: 0.27, y: 0.81, width: 0.03, height: 0.016))
        ]
        let profScanned = ProfileInspector.enrichProfileMastery(
            items: InventoryMatcher.matchGrid(lines: realProfileLines, index: profIdx),
            lines: realProfileLines,
            image: nil
        )
        let masteredNames = Set(profScanned.filter(\.isMastered).map(\.name))
        let skippedNames = Set(profScanned.filter { !$0.isMastered }.map(\.name))
        let expectedMastered: Set<String> = [
            "Acceltra", "Acceltra Prime", "Ack & Brunt", "Acrid",
            "Afuris", "Akarius", "Akbolto Prime", "Akbronco", "Bo"
        ]
        let expectedGrey: Set<String> = [
            "Adarza Kavat", "Aegrit", "Aeolak", "Afentis",
            "Afentis Prime", "Afuris Prime", "Akarius Prime", "Akbolto", "Volt"
        ]
        t.checkEqual(masteredNames, expectedMastered, "All 9 MAX RANK tiles (including short Bo) marked mastered")
        t.checkEqual(skippedNames, expectedGrey, "All 9 grey tiles (including Afuris Prime & Volt) skipped cleanly")

        // 4. Weapon-to-weapon dependencies ("Keep Tipedo to craft Lesion") & Clan Dojo lab detection
        let meleeJSON = """
        [
          {
            "uniqueName": "/Lotus/Weapons/Tenno/Melee/Staff/MonkSpade/TnoMonkStaff",
            "name": "Tipedo",
            "masterable": true,
            "masteryReq": 3,
            "bpCost": 20000,
            "components": [{"uniqueName": "/Lotus/Types/Recipes/Weapons/TipedoBlueprint", "itemCount": 1}]
          },
          {
            "uniqueName": "/Lotus/Weapons/Infested/Melee/TipedoStaff/InfTipedoStaff",
            "name": "Lesion",
            "masterable": true,
            "masteryReq": 9,
            "bpCost": 25000,
            "components": [
              {"uniqueName": "/Lotus/Types/Recipes/Weapons/InfTipedoBlueprint", "itemCount": 1},
              {"uniqueName": "/Lotus/Weapons/Tenno/Melee/Staff/MonkSpade/TnoMonkStaff", "itemCount": 1}
            ]
          },
          {
            "uniqueName": "/Lotus/Weapons/ClanTech/Energy/Amprex",
            "name": "Amprex",
            "masterable": true,
            "masteryReq": 10,
            "bpCost": 50000,
            "components": [{"uniqueName": "/Lotus/Weapons/ClanTech/Energy/ChainLightningRifleBlueprint", "itemCount": 1}]
          },
          {
            "uniqueName": "/Lotus/Weapons/Tenno/Rifle/MK1Braton",
            "name": "MK1-Braton",
            "masterable": true,
            "masteryReq": 0
          }
        ]
        """.data(using: .utf8)!
        let rawItems = MasteryMath.parseCategoryJSON(meleeJSON, categoryLabel: "Melee")
        let resolved = MasteryMath.resolveCrossItemDependencies(rawItems)
        let tipedo = resolved.first { $0.name == "Tipedo" }
        let lesion = resolved.first { $0.name == "Lesion" }
        let amprex = resolved.first { $0.name == "Amprex" }
        t.checkEqual(tipedo?.usedToCraft, ["Lesion"], "Tipedo warns it is consumed to craft Lesion")
        t.check(lesion?.components.contains(where: { $0.name == "Tipedo" }) == true, "Lesion component resolved to Tipedo")
        t.checkEqual(amprex?.clanLab, "Energy Lab", "Amprex detected as Clan Dojo Energy Lab")

        // 5. Missing Primes checklist (owned relics + platToFinish) & Ease Advisor ranking
        let store = DataStore()
        let pData = """
        [
          {"name": "Ash Prime Set", "custom_avg": "95", "today_vol": "5", "yesterday_vol": "5"},
          {"name": "Ash Prime Blueprint", "custom_avg": "15", "today_vol": "5", "yesterday_vol": "5"},
          {"name": "Ash Prime Chassis Blueprint", "custom_avg": "10", "today_vol": "5", "yesterday_vol": "5"},
          {"name": "Ash Prime Neuroptics Blueprint", "custom_avg": "20", "today_vol": "5", "yesterday_vol": "5"},
          {"name": "Ash Prime Systems Blueprint", "custom_avg": "12", "today_vol": "5", "yesterday_vol": "5"}
        ]
        """.data(using: .utf8)!
        let fData = """
        {
          "eqmt": {
            "Ash Prime": {
              "type": "Warframes", "vaulted": true,
              "parts": {
                "Ash Prime Blueprint": {"count": 1, "ducats": 45, "vaulted": true},
                "Ash Prime Chassis": {"count": 1, "ducats": 15, "vaulted": true},
                "Ash Prime Neuroptics": {"count": 1, "ducats": 45, "vaulted": true},
                "Ash Prime Systems": {"count": 1, "ducats": 65, "vaulted": true}
              }
            }
          },
          "relics": {
            "Neo": {
              "A1": {
                "vaulted": true,
                "rare1": "Ash Prime Systems",
                "uncommon1": "Ash Prime Blueprint",
                "uncommon2": "Ash Prime Blueprint",
                "common1": "Ash Prime Chassis",
                "common2": "Ash Prime Chassis",
                "common3": "Ash Prime Chassis"
              }
            }
          }
        }
        """.data(using: .utf8)!
        store.loadForTesting(prices: pData, filtered: fData, slimDrops: slim)

        let inv = InventoryStore(directory: tmpBase.appendingPathComponent("mp-inv"))
        inv.setCount(1, for: "Ash Prime Blueprint")
        inv.setCount(1, for: "Ash Prime Chassis Blueprint")
        inv.setCount(1, for: "Ash Prime Neuroptics Blueprint")
        inv.setCount(4, for: "Neo A1 Relic") // Player owns 4 relics that drop the missing Systems!

        let fStore = FoundryStore(directory: tmpBase.appendingPathComponent("mp-foundry"))
        _ = fStore.importMasteredList("") // noop sanity
        for item in resolved {
            // Seed resolved test weapons alongside Ash Prime
            _ = item
        }
        fStore.seedFromPrimeSets(store.sets)

        let checklist = fStore.primeChecklist(store: store, inventory: inv)
        let ashRow = checklist.first { $0.primeSet.id == "Ash Prime" }
        t.checkEqual(ashRow?.ownedUnits, 3, "Ash Prime shows 3/4 parts owned")
        t.checkApprox(ashRow?.platToFinish ?? 0, 12.0, "Cost to finish is only the 12p missing Systems")
        t.checkEqual(ashRow?.ownedRelicsForMissingCount, 4, "Highlights 4 owned Neo A1 relics for missing Systems")

        let wfInfoImport = "{\"Ash Prime\": {\"mastered\": true}}"
        t.checkEqual(fStore.importMasteredList(wfInfoImport), 1, "WFInfo equipment.json mastered import works")
        t.check(fStore.isMastered("Ash Prime"), "Ash Prime marked mastered after import")
    }
}

@MainActor
func runReviewFixTests(_ t: TestSuite) async {
    await t.group("Detected trades wait until they complete") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rl-trade-\(UUID().uuidString)")
        let store = TradeStore(directory: dir)
        store.ordersProvider = { [] }
        let t0 = Date()
        store.recordCurrency(CurrencyReading(credits: 1_000_000, platinum: 500), now: t0)
        store.stageDetectedTrade(partner: "Buyer", itemsGiven: ["Ash Prime Set"], platGiven: 0,
                                 itemsReceived: [], platReceived: 60, now: t0.addingTimeInterval(30))
        t.checkEqual(store.trades.count, 0, "Trade seen on the confirmation screen isn't logged yet")
        t.checkEqual(store.unconfirmedTrades.count, 1, "Trade is held as unconfirmed")
        store.stageDetectedTrade(partner: "Buyer", itemsGiven: ["Ash Prime Set"], platGiven: 0,
                                 itemsReceived: [], platReceived: 60, now: t0.addingTimeInterval(40))
        t.checkEqual(store.unconfirmedTrades.count, 1, "Seeing the same screen again doesn't duplicate it")
        store.recordCurrency(CurrencyReading(credits: 1_000_000, platinum: 530), now: t0.addingTimeInterval(60))
        t.checkEqual(store.trades.count, 0, "A different plat change doesn't confirm it")
        store.recordCurrency(CurrencyReading(credits: 1_000_000, platinum: 560), now: t0.addingTimeInterval(90))
        t.checkEqual(store.trades.count, 1, "Plat rising by the trade's 60p confirms it")
        t.checkEqual(store.unconfirmedTrades.count, 0, "Confirmed trade leaves the unconfirmed list")

        let swap = store.stageDetectedTrade(partner: "Friend", itemsGiven: ["Lith A1 Relic"], platGiven: 0,
                                            itemsReceived: ["Meso B2 Relic"], platReceived: 0)
        store.discardDetectedTrade(id: swap.id)
        t.checkEqual(store.trades.count, 1, "A cancelled trade is discarded, not logged")
        let swap2 = store.stageDetectedTrade(partner: "Friend", itemsGiven: ["Lith A1 Relic"], platGiven: 0,
                                             itemsReceived: ["Meso B2 Relic"], platReceived: 0,
                                             now: Date().addingTimeInterval(300))
        store.confirmDetectedTrade(id: swap2.id)
        t.checkEqual(store.trades.count, 2, "User can confirm a no-plat trade")
        t.check(!TradeCompletion.platinumConfirms(before: nil, after: 100, netPlat: 20), "No 'before' reading never auto-confirms")
        try? FileManager.default.removeItem(at: dir)
    }

    await t.group("Mark as sold only falls back when /close is unavailable") {
        t.check(MarketStore.closeEndpointUnavailable(404), "404 falls back")
        t.check(MarketStore.closeEndpointUnavailable(405), "405 falls back")
        t.check(!MarketStore.closeEndpointUnavailable(nil), "Timeout / no answer doesn't fall back")
        t.check(!MarketStore.closeEndpointUnavailable(429), "Rate limit doesn't fall back")
        t.check(!MarketStore.closeEndpointUnavailable(500), "Server error doesn't fall back")
        t.check(!MarketStore.closeEndpointUnavailable(401), "Expired sign-in doesn't fall back")
    }

    await t.group("Rate limiter spaces out requests that arrive together") {
        let limiter = MarketRateLimiter()
        let now = Date()
        let a = await limiter.reserveSlot(now: now)
        let b = await limiter.reserveSlot(now: now)
        let c = await limiter.reserveSlot(now: now)
        t.checkApprox(a, 0, "First request goes straight away")
        t.checkApprox(b, 0.36, "Second waits one slot")
        t.checkApprox(c, 0.72, "Third waits two slots")
    }

    await t.group("Live Sync stops itself when idle") {
        let now = Date()
        t.check(!LiveSyncPolicy.shouldStop(lastActivity: now.addingTimeInterval(-60), now: now), "Keeps running after 1 minute")
        t.check(LiveSyncPolicy.shouldStop(lastActivity: now.addingTimeInterval(-301), now: now), "Stops after 5 minutes idle")
    }

    await t.group("v1.7 follow-up: ambiguous same-plat trades, unconfirmed proof pruning & Riven FIFO") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rl-followup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = TradeStore(directory: dir)
        store.ordersProvider = { [] }
        let t0 = Date()
        store.recordCurrency(CurrencyReading(credits: 500_000, platinum: 500), now: t0)

        // BuyerA cancels a 20p trade, BuyerB completes a 20p trade 2 minutes later (both staged at platBefore = 500)
        _ = store.stageDetectedTrade(partner: "BuyerA", itemsGiven: ["Braton Prime Set"], platGiven: 0,
                                     itemsReceived: [], platReceived: 20, now: t0.addingTimeInterval(20))
        let second = store.stageDetectedTrade(partner: "BuyerB", itemsGiven: ["Lex Prime Set"], platGiven: 0,
                                              itemsReceived: [], platReceived: 20, now: t0.addingTimeInterval(140))
        t.checkEqual(store.unconfirmedTrades.count, 2, "Two distinct 20p candidates staged")

        // A single +20p move is ambiguous across two candidates, so neither should blindly double-confirm
        store.recordCurrency(CurrencyReading(credits: 500_000, platinum: 520), now: t0.addingTimeInterval(180))
        t.checkEqual(store.trades.count, 0, "Ambiguous +20p doesn't double-confirm both trades")
        t.checkEqual(store.unconfirmedTrades.count, 2, "Both stay staged for user confirmation")

        // Once the cancelled first trade is discarded, a subsequent unique match auto-confirms cleanly
        store.discardDetectedTrade(id: store.unconfirmedTrades.last!.id)
        store.recordCurrency(CurrencyReading(credits: 500_000, platinum: 520), now: t0.addingTimeInterval(185))
        t.checkEqual(store.trades.count, 1, "Unambiguous single candidate auto-confirms")
        t.checkEqual(store.trades.first?.partner, second.partner, "Confirmed the remaining BuyerB trade")

        // Expired proof pruning also cleans abandoned unconfirmedTrades screenshots
        var oldCand = store.stageDetectedTrade(partner: "OldTrader", itemsGiven: ["Forma"], platGiven: 0,
                                               itemsReceived: [], platReceived: 10,
                                               now: t0.addingTimeInterval(-20 * 86_400))
        let dummyProof = "stale-proof.png"
        try? Data([0x89, 0x50]).write(to: store.proofsDir.appendingPathComponent(dummyProof))
        // Re-save with dummy proof filename via JSON round-trip simulation
        oldCand.proofFilename = dummyProof
        let detFile = dir.appendingPathComponent("unconfirmed_trades.json")
        try? JSONEncoder().encode([oldCand]).write(to: detFile)
        let reloaded = TradeStore(directory: dir)
        reloaded.pruneExpiredProofs(retentionDays: 14, now: t0)
        t.checkEqual(reloaded.unconfirmedTrades.first?.proofFilename, nil, "Expired unconfirmed trade proof cleared")
        t.check(!FileManager.default.fileExists(atPath: reloaded.proofsDir.appendingPathComponent(dummyProof).path),
                "Expired unconfirmed trade proof PNG deleted from disk")

        // RivenWatch FIFO eviction preserves recent offline sellers instead of intersecting with .prefix(8)
        var watch = RivenWatch(weaponSlug: "torid", weaponName: "Torid", requiredPositives: ["critical_chance"],
                               requireNegative: false, maxBuyoutPlat: 500)
        t.check(watch.rememberAuction("a1", limit: 3), "First auction is new")
        t.check(!watch.rememberAuction("a1", limit: 3), "Same auction isn't re-alerted")
        _ = watch.rememberAuction("a2", limit: 3)
        _ = watch.rememberAuction("a3", limit: 3)
        _ = watch.rememberAuction("a4", limit: 3) // evicts oldest "a1", keeps "a2", "a3", "a4"
        t.checkEqual(watch.seenAuctionIDs.count, 3, "FIFO caps seen set at limit")
        t.check(watch.seenAuctionIDs.contains("a2") && watch.seenAuctionIDs.contains("a3"),
                "Recent offline auctions remain remembered")
        t.check(!watch.seenAuctionIDs.contains("a1"), "Oldest auction evicted first")

        // Backward-compatible decoding of v1.7 RivenWatch JSON (without seenAuctionOrder key)
        let legacyJSON = """
        {
          "id": "\(UUID().uuidString)",
          "weaponSlug": "torid",
          "weaponName": "Torid",
          "requiredPositives": ["critical_chance"],
          "requireNegative": false,
          "maxBuyoutPlat": 400,
          "enabled": true,
          "seenAuctionIDs": ["x1", "x2"]
        }
        """.data(using: .utf8)!
        let decodedWatch = try JSONDecoder().decode(RivenWatch.self, from: legacyJSON)
        t.checkEqual(decodedWatch.seenAuctionIDs.count, 2, "Legacy RivenWatch JSON decodes seenAuctionIDs")
        t.checkEqual(decodedWatch.seenAuctionOrder.count, 2, "Legacy RivenWatch JSON seeds seenAuctionOrder")
    }

    await t.group("Extended Profile equipment categories, hovered XP & COMPLETED counter") {
        // Misc.json parsing extracts K-Drives (6k XP), Kitguns (Solaris + Deimos), and Amps (Mote Prism -> Mote Amp)
        let miscJSON = """
        [
          {"name":"Bad Baby","type":"K-Drive Component","masterable":true},
          {"name":"Catchmoon","type":"Kitgun Component","masterable":true},
          {"name":"Sporelacer","type":"Pistol","masterable":false},
          {"name":"Mote Prism","type":"Amp","masterable":false},
          {"name":"Raplak Prism","type":"Amp","masterable":false},
          {"name":"Mote Scaffold","type":"Amp","masterable":false},
          {"name":"Amphitheater Scene","type":"Captura","masterable":false}
        ]
        """.data(using: .utf8)!
        let misc = MasteryMath.parseMiscMasterableJSON(miscJSON)
        t.checkEqual(misc.count, 5, "Misc parser picks K-Drives, Solaris/Deimos Kitguns, and Amp Prisms only")
        let badBaby = misc.first { $0.name == "Bad Baby" }
        t.checkEqual(badBaby?.category, "K-Drives", "K-Drive categorized cleanly")
        t.checkEqual(badBaby?.masteryXP, 6_000, "K-Drive awards 6,000 Mastery XP")
        t.check(misc.contains { $0.name == "Sporelacer" && $0.category == "Kitguns" }, "Deimos Kitgun included")
        t.check(misc.contains { $0.name == "Mote Amp" && $0.category == "Amps" }, "Mote Prism normalized to Mote Amp")
        t.check(misc.contains { $0.name == "Raplak Prism" && $0.category == "Amps" }, "Operator Amp Prism included")

        // Pets.json forces Venari / Venari Prime even when WFCD marks masterable=false, skipping mutagens
        let petsJSON = """
        [
          {"name":"Venari","type":"Warframe","masterable":false},
          {"name":"Venari Prime","type":"Warframe","masterable":false},
          {"name":"Adra Mutagen","type":"Pet","masterable":false},
          {"name":"Huras Kubrow","type":"Pet","masterable":true}
        ]
        """.data(using: .utf8)!
        let pets = MasteryMath.parseCategoryJSON(petsJSON, categoryLabel: "Pets")
        t.checkEqual(pets.map(\.name).sorted(), ["Huras Kubrow", "Venari", "Venari Prime"],
                     "Venari & Venari Prime included in Pets while mutagens stay excluded")

        // Real Show Profile → Equipment capture: COMPLETED 406/802, icon-prefixed "A VERITUX", and hovered "EQUINOX" XP
        let lines = [
            OCRLine(text: "COMPLETED", rect: CGRect(x: 0.08, y: 0.32, width: 0.07, height: 0.02)),
            OCRLine(text: "406/802", rect: CGRect(x: 0.19, y: 0.32, width: 0.06, height: 0.02)),
            OCRLine(text: "A VERITUX", rect: CGRect(x: 0.92, y: 0.26, width: 0.06, height: 0.015)),
            OCRLine(text: "MAX RANK", rect: CGRect(x: 0.92, y: 0.28, width: 0.05, height: 0.014)),
            OCRLine(text: "EQUINOX", rect: CGRect(x: 0.50, y: 0.48, width: 0.06, height: 0.015)),
            OCRLine(text: "Used 0.2%", rect: CGRect(x: 0.50, y: 0.53, width: 0.05, height: 0.014)),
            OCRLine(text: "XP 3,553,545", rect: CGRect(x: 0.50, y: 0.55, width: 0.06, height: 0.014)),
            OCRLine(text: "EXERGIS", rect: CGRect(x: 0.62, y: 0.65, width: 0.06, height: 0.015)),
            OCRLine(text: "KUVA BRAMMA", rect: CGRect(x: 0.20, y: 0.48, width: 0.07, height: 0.015)),
            OCRLine(text: "XP 1,200,000", rect: CGRect(x: 0.20, y: 0.55, width: 0.06, height: 0.014))
        ]
        let hdr = ProfileInspector.parseHeader(lines: lines)
        t.checkEqual(hdr?.completedCount, 406, "Parses Profile COMPLETED 406/802 numerator")
        t.checkEqual(hdr?.profileTotalCount, 802, "Parses Profile COMPLETED 406/802 denominator")

        let idx = ["Veritux", "Equinox", "Exergis", "Kuva Bramma"].map { IndexEntry(norm: Matcher.norm($0), name: $0) }
        let matched = InventoryMatcher.matchGrid(lines: lines, index: idx)
        let enriched = ProfileInspector.enrichProfileMastery(items: matched, lines: lines, image: nil)
        t.checkEqual(enriched.first { $0.name == "Veritux" }?.isMastered, true, "1-char icon prefix 'A VERITUX' matched and marked mastered")
        t.checkEqual(enriched.first { $0.name == "Equinox" }?.isMastered, true, "Hovered Rank-30 tile with XP >= 900k recovered as mastered")
        t.checkEqual(enriched.first { $0.name == "Exergis" }?.isMastered, false, "Grey unmastered tile stays unmastered")
        t.checkEqual(enriched.first { $0.name == "Kuva Bramma" }?.isMastered, false, "Rank-40 hovered item does not falsely mark mastered from 1.2M XP alone")

        // Real MR sync stores Star Chart/Intrinsics bonus XP as an offset so newly mastered gear advances MR
        let savedBonus = UserDefaults.standard.object(forKey: "bonusMasteryXP")
        let savedOverride = UserDefaults.standard.object(forKey: "syncedTotalMasteryXP")
        defer {
            if let savedBonus { UserDefaults.standard.set(savedBonus, forKey: "bonusMasteryXP") }
            else { UserDefaults.standard.removeObject(forKey: "bonusMasteryXP") }
            if let savedOverride { UserDefaults.standard.set(savedOverride, forKey: "syncedTotalMasteryXP") }
            else { UserDefaults.standard.removeObject(forKey: "syncedTotalMasteryXP") }
        }
        let mrDir = FileManager.default.temporaryDirectory.appendingPathComponent("reliclens-mr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: mrDir) }
        let fs = FoundryStore(directory: mrDir)
        let wfJSON = """
        [
          {"name":"Excalibur","masterable":true,"masteryReq":0},
          {"name":"Wisp Prime","masterable":true,"masteryReq":0}
        ]
        """.data(using: .utf8)!
        fs.seedFromPrimeSets([])
        let eq = MasteryMath.parseCategoryJSON(wfJSON, categoryLabel: "Warframes")
        // Seed catalogue via cache round-trip in temp dir
        if let enc = try? JSONEncoder().encode(eq) {
            try? enc.write(to: mrDir.appendingPathComponent("equipment_catalogue.json"))
        }
        let fs2 = FoundryStore(directory: mrDir)
        fs2.setMastered(true, for: "Excalibur") // 6,000 equip XP
        fs2.setInGameMastery(rank: 25, xpToNextRank: 45_000)
        let ds = DataStore()
        let pBefore = fs2.progress(using: ds)
        t.checkEqual(pBefore.rank, 25, "Synced MR reports MR 25")
        t.checkEqual(pBefore.xpRemainingToNextRank, 45_000, "Synced MR reports exact 45,000 XP to MR 26")
        t.check(pBefore.bonusXP > 1_500_000, "Star Chart/Intrinsics bonus offset stored")
        fs2.setMastered(true, for: "Wisp Prime") // +6,000 equip XP
        let pAfter = fs2.progress(using: ds)
        t.checkEqual(pAfter.xpRemainingToNextRank, 39_000, "Mastering a new Warframe reduces XP to MR 26 by 6,000")
    }
}

func runRelicPlannerTests(_ t: TestSuite) async {
    await t.group("Relic Planner squad value and odds") {
        // Neo K7 as shown in AlecaFrame's docs (Exceptional, squad 4: 8p / 46 ducats).
        let neoK7 = Relic(id: "Neo K7", vaulted: false, drops: [
            Drop(rarity: .common, name: "Burston Prime Receiver"),
            Drop(rarity: .common, name: "Fulmin Prime Barrel"),
            Drop(rarity: .common, name: "Forma Blueprint"),
            Drop(rarity: .uncommon, name: "Baruuk Prime Chassis Blueprint"),
            Drop(rarity: .uncommon, name: "Gunsen Prime Handle"),
            Drop(rarity: .rare, name: "Khora Prime Neuroptics Blueprint")])
        let plat: [String: Double] = ["Burston Prime Receiver": 3, "Fulmin Prime Barrel": 6,
                                      "Baruuk Prime Chassis Blueprint": 4, "Gunsen Prime Handle": 7,
                                      "Khora Prime Neuroptics Blueprint": 19]
        let duc: [String: Double] = ["Burston Prime Receiver": 15, "Fulmin Prime Barrel": 15,
                                     "Baruuk Prime Chassis Blueprint": 45, "Gunsen Prime Handle": 45,
                                     "Khora Prime Neuroptics Blueprint": 100]
        var owned: [String: Int] = ["Fulmin Prime Barrel": 2]
        var relics: [String: Int] = ["Neo K7": 12]
        let sets: [String: String] = ["Burston Prime Receiver": "Burston Prime", "Fulmin Prime Barrel": "Fulmin Prime",
                                      "Baruuk Prime Chassis Blueprint": "Baruuk Prime", "Gunsen Prime Handle": "Gunsen Prime",
                                      "Khora Prime Neuroptics Blueprint": "Khora Prime"]
        var mastered: Set<String> = ["Khora Prime"]
        func ctx() -> RelicPlannerContext {
            RelicPlannerContext(plat: { plat[$0] ?? 0 }, ducats: { duc[$0] ?? 0 },
                                ownedItem: { owned[$0] ?? 0 }, ownedRelic: { relics[$0] ?? 0 },
                                setForPart: { sets[$0] }, isMastered: { mastered.contains($0) })
        }
        t.checkApprox(RelicPlanner.value(neoK7, .exceptional, squad: 4, ducats: false, ctx: ctx()), 8.02, "Squad 4 plat matches AlecaFrame's 8p")
        t.checkApprox(RelicPlanner.value(neoK7, .exceptional, squad: 4, ducats: true, ctx: ctx()), 46.04, "Squad 4 ducats matches AlecaFrame's 46")
        t.checkApprox(RelicPlanner.value(neoK7, .exceptional, squad: 1, ducats: false, ctx: ctx()), 4.29, "Solo is the plain average")
        t.checkApprox(RelicPlanner.value(neoK7, .exceptional, squad: 2, ducats: false, ctx: ctx()), 6.16, "Squad 2")
        t.checkApprox(RelicPlanner.value(neoK7, .exceptional, squad: 3, ducats: true, ctx: ctx()), 40.9, tol: 0.05, "Squad 3 ducats")
        t.checkApprox(RelicPlanner.atLeastOne(0.2333, squad: 4), 0.6545, tol: 0.001, "Common at least once in 4")
        t.checkApprox(RelicPlanner.atLeastOne(0.13, squad: 4), 0.4271, tol: 0.001, "Uncommon at least once in 4")
        t.checkApprox(RelicPlanner.atLeastOne(0.04, squad: 4), 0.1507, tol: 0.001, "Rare at least once in 4")
        t.checkEqual(RelicPlanner.traceCost(.radiant), 100, "Radiant costs 100 traces")
        let gain = RelicPlanner.upgradeGainPer100Traces(neoK7, squad: 1, ducats: false, ctx: ctx())
        t.checkApprox(gain, RelicPlanner.value(neoK7, .radiant, squad: 1, ducats: false, ctx: ctx())
                      - RelicPlanner.value(neoK7, .intact, squad: 1, ducats: false, ctx: ctx()), "Upgrade gain is Radiant minus Intact")

        t.checkEqual(RelicPlanner.missingItems(neoK7, ctx: ctx()), 3, "Missing: not owned, not mastered, not Forma")
        t.check(!RelicPlanner.allRewardsOwned(neoK7, ctx: ctx()), "Not every reward owned yet")
        owned["Burston Prime Receiver"] = 1; mastered.formUnion(["Baruuk Prime", "Gunsen Prime"])
        t.check(RelicPlanner.allRewardsOwned(neoK7, ctx: ctx()), "Owned or mastered every Prime part")

        var f = RelicPlannerFilter(); f.tenOrMore = true
        t.check(RelicPlanner.matches(neoK7, filter: f, ctx: ctx()), "12 copies passes 10+")
        relics["Neo K7"] = 3
        t.check(!RelicPlanner.matches(neoK7, filter: f, ctx: ctx()), "3 copies fails 10+")
        f = RelicPlannerFilter(); f.onlyOwned = true; relics["Neo K7"] = 0
        t.check(!RelicPlanner.matches(neoK7, filter: f, ctx: ctx()), "Only owned hides unowned relics")

        let cheap = Relic(id: "Lith A1", vaulted: true, drops: [Drop(rarity: .common, name: "Forma Blueprint")])
        let order = RelicPlanner.sorted([cheap, neoK7], sort: .platProfit, ref: .intact, squad: 4, ctx: ctx()).map(\.id)
        t.checkEqual(order, ["Neo K7", "Lith A1"], "Sorts by plat value, highest first")
        t.checkEqual(RelicPlanner.sorted([neoK7, cheap], sort: .name, ref: .intact, squad: 4, ctx: ctx()).map(\.id),
                     ["Lith A1", "Neo K7"], "Name sort is alphabetical")
    }
}

func runRelicOddsFixTests(_ t: TestSuite) async {
    await t.group("From Relics odds count a shared relic once per crack") {
        // One copy that drops both missing parts can only give one of them.
        t.checkApprox(RelicPlanner.setCompletionProbability(missing: [1, 1], relicDrops: [([0: 0.5, 1: 0.5], 1)]),
                      0.0, tol: 1e-12, "One crack can't give two different parts")
        // Two copies: one must give A and the other B, in either order: 2 × 0.5 × 0.5.
        t.checkApprox(RelicPlanner.setCompletionProbability(missing: [1, 1], relicDrops: [([0: 0.5, 1: 0.5], 2)]),
                      0.5, tol: 1e-12, "Two cracks of a shared relic: 2 × 0.5 × 0.5")
        // Separate relics are independent, so the joint answer equals the per-part product.
        let independent = RelicPlanner.setCompletionProbability(missing: [1, 1],
                                                                relicDrops: [([0: 0.1], 3), ([1: 0.2], 2)])
        t.checkApprox(independent, (1 - pow(0.9, 3)) * (1 - pow(0.8, 2)), tol: 1e-12,
                      "Separate relics match the per-part product")
        // A single part needing two copies matches the per-part calculation.
        t.checkApprox(RelicPlanner.setCompletionProbability(missing: [2], relicDrops: [([0: 0.2], 4)]),
                      RelicPlanner.partCompletionProbability(missingCount: 2, relicDrops: [(0.2, 4)]), tol: 1e-12,
                      "Dual-part need matches the single-part maths")
        t.checkApprox(RelicPlanner.setCompletionProbability(missing: [0, 0], relicDrops: []), 1.0, tol: 1e-12,
                      "Nothing missing is certain")
        t.checkApprox(RelicPlanner.setCompletionProbability(missing: [1, 1, 1], relicDrops: [([0: 0.3, 1: 0.3, 2: 0.3], 2)]),
                      0.0, tol: 1e-12, "Fewer relics than missing parts is impossible")

        // Through primeCompletionOdds: one relic drops both missing parts of a set.
        let blade = "Test Prime Blade", handle = "Test Prime Handle"
        let testSet = PrimeSet(id: "Test Prime", type: "Melee", vaulted: false, parts: [
            PrimeSetPart(name: blade, requiredCount: 1, ducats: 45, vaulted: false),
            PrimeSetPart(name: handle, requiredCount: 1, ducats: 45, vaulted: false)
        ])
        let shared = Relic(id: "Meso T1", vaulted: false, drops: [
            Drop(rarity: .common, name: "Forma Blueprint"),
            Drop(rarity: .common, name: "Forma Blueprint"),
            Drop(rarity: .common, name: "Forma Blueprint"),
            Drop(rarity: .uncommon, name: blade),
            Drop(rarity: .uncommon, name: handle),
            Drop(rarity: .rare, name: "Forma Blueprint")
        ])
        func odds(copies: Int) -> PrimeRelicOdds? {
            RelicPlanner.primeCompletionOdds(sets: [testSet], mastered: [], refinement: .radiant,
                                             relicsDropping: { $0 == blade || $0 == handle ? [(shared, .uncommon)] : [] },
                                             ownedItem: { _ in 0 },
                                             ownedRelic: { $0 == "Meso T1" ? copies : 0 }).first
        }
        let p = 0.20 / 1.0001
        let one = odds(copies: 1)
        t.checkApprox(one?.completionProbability ?? -1, 0, tol: 1e-12,
                      "One shared relic can't complete a set missing two parts (was \(p * p))")
        t.checkApprox(one?.partOdds.first?.probability ?? -1, p, tol: 1e-9, "Each part still shows its own chance")
        t.checkEqual(one?.totalRelevantOwnedRelics, 1, "A shared relic is counted once")
        t.checkApprox(odds(copies: 2)?.completionProbability ?? -1, 2 * p * p, tol: 1e-9,
                      "Two shared relics: 2 × p(blade) × p(handle)")
        t.checkApprox(odds(copies: 3)?.completionProbability ?? -1,
                      1 - 2 * pow(1 - p, 3) + pow(1 - 2 * p, 3), tol: 1e-9,
                      "Three shared relics: inclusion–exclusion over both parts")
    }

    await t.group("Relic drop index") {
        let a = Relic(id: "Axi Z9", vaulted: true, drops: [Drop(rarity: .rare, name: "Part X")])
        let b = Relic(id: "Lith B2", vaulted: false, drops: [Drop(rarity: .common, name: "Part X"),
                                                             Drop(rarity: .uncommon, name: "Part X")])
        let c = Relic(id: "Lith A1", vaulted: false, drops: [Drop(rarity: .uncommon, name: "Part X")])
        let idx = DataStore.buildDropIndex([a, b, c])
        t.checkEqual(idx["Part X"]?.map(\.relic.id), ["Lith A1", "Lith B2", "Axi Z9"],
                     "Unvaulted relics first, then by ID")
        t.checkEqual(idx["Part X"]?.first(where: { $0.relic.id == "Lith B2" })?.rarity, .common,
                     "A relic listing a part twice appears once, with its first rarity")
        t.check(idx["Nothing"] == nil, "Unknown items have no relics")
    }
}

@MainActor
func runParityTests(_ t: TestSuite) async {
    await t.group("AlecaFrame Parity (T-024 to T-030)") {
        // T-024: Era detection & ranked owned-relic recommendations
        let rAxi1 = Relic(id: "Axi A1", vaulted: false, drops: [
            Drop(rarity: .rare, name: "Wisp Prime Blueprint"),
            Drop(rarity: .common, name: "Forma Blueprint")
        ])
        let rAxi2 = Relic(id: "Axi B2", vaulted: true, drops: [
            Drop(rarity: .rare, name: "Ash Prime Systems Blueprint"),
            Drop(rarity: .common, name: "Forma Blueprint")
        ])
        let rLith = Relic(id: "Lith L1", vaulted: false, drops: [
            Drop(rarity: .rare, name: "Ash Prime Systems Blueprint")
        ])
        let hitsAxi = [
            RelicHit(relicID: "Axi A1", refinement: .intact, count: 3, rect: CGRect(x: 0.1, y: 0.2, width: 0.1, height: 0.1)),
            RelicHit(relicID: "Axi C3", refinement: .intact, count: 1, rect: CGRect(x: 0.25, y: 0.2, width: 0.1, height: 0.1)),
            RelicHit(relicID: "Axi D4", refinement: .intact, count: 1, rect: CGRect(x: 0.4, y: 0.2, width: 0.1, height: 0.1))
        ]
        t.checkEqual(RelicPlanner.detectEra(from: hitsAxi), "Axi", "T-024 detects dominant Axi era")
        let mixedHits = [
            RelicHit(relicID: "Axi A1", refinement: .intact, count: 1, rect: .zero),
            RelicHit(relicID: "Lith L1", refinement: .intact, count: 1, rect: .zero)
        ]
        t.checkEqual(RelicPlanner.detectEra(from: mixedHits), nil, "T-024 returns nil for mixed eras")

        let recCtx = RelicPlannerContext(
            plat: { $0.contains("Ash") ? 45.0 : ($0.contains("Wisp") ? 20.0 : 0.0) },
            ducats: { $0.contains("Forma") ? 0.0 : 100.0 },
            ownedItem: { _ in 0 },
            ownedRelic: { ["Axi A1": 4, "Axi B2": 2, "Lith L1": 9][$0] ?? 0 },
            setForPart: { _ in nil },
            isMastered: { _ in false }
        )
        let recs = RelicPlanner.recommendations(relics: [rAxi1, rAxi2, rLith],
                                                era: "Axi",
                                                visibleIDs: ["Axi A1"],
                                                sort: .platProfit,
                                                ref: .radiant,
                                                squad: 4,
                                                limit: 5,
                                                ctx: recCtx)
        t.checkEqual(recs.map(\.relic.id), ["Axi B2", "Axi A1"], "T-024 filters to Axi era and ranks highest plat first")
        t.checkEqual(recs[0].isVisibleOnScreen, false, "T-024 marks scrolled-off top relic as not visible")
        t.checkEqual(recs[1].isVisibleOnScreen, true, "T-024 marks on-screen relic as visible")

        // T-025 & T-027: RewardCardMeta + InventoryFilter & filtered totals
        let pDir = FileManager.default.temporaryDirectory.appendingPathComponent("reliclens-parity-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pDir) }
        let pStore = DataStore()
        let samplePrices = """
        [
          {"name":"Ash Prime Set","custom_avg":"80","today_vol":"12"},
          {"name":"Ash Prime Systems Blueprint","custom_avg":"40","today_vol":"5"},
          {"name":"Fang Prime Set","custom_avg":"20","today_vol":"20"},
          {"name":"Fang Prime Blade","custom_avg":"6","today_vol":"10"},
          {"name":"Fang Prime Handle","custom_avg":"6","today_vol":"10"},
          {"name":"Forma Blueprint","custom_avg":"0","today_vol":"0"}
        ]
        """.data(using: .utf8)!
        let sampleFiltered = """
        {
          "relics": {},
          "eqmt": {
            "Ash Prime": {
              "type": "Warframes", "vaulted": true,
              "parts": {
                "Ash Prime Systems": {"count": 1, "ducats": 65, "vaulted": true}
              }
            },
            "Fang Prime": {
              "type": "Melee", "vaulted": false,
              "parts": {
                "Fang Prime Blade": {"count": 2, "ducats": 15, "vaulted": false},
                "Fang Prime Handle": {"count": 2, "ducats": 25, "vaulted": false}
              }
            }
          }
        }
        """.data(using: .utf8)!
        pStore.loadForTesting(prices: samplePrices, filtered: sampleFiltered)
        let pInv = InventoryStore(directory: pDir)
        pInv.setCount(1, for: "Ash Prime Systems Blueprint")
        pInv.setCount(2, for: "Fang Prime Blade")
        pInv.setCount(2, for: "Fang Prime Handle")

        let ashMeta = pInv.rewardCardMeta(for: "Ash Prime Systems Blueprint", using: pStore, isMastered: { $0 == "Ash Prime" })
        t.checkEqual(ashMeta.fullSetPlat, 80.0, "T-025 includes full set plat price")
        t.checkEqual(ashMeta.ownedNeededText, "1/1", "T-025 formats owned/needed per part")
        t.checkEqual(ashMeta.isMastered, true, "T-025 marks mastered set")
        t.checkEqual(ashMeta.isVaulted, true, "T-025 marks vaulted item")

        let fangMeta = pInv.rewardCardMeta(for: "Fang Prime Blade", using: pStore, isMastered: { _ in false })
        t.checkEqual(fangMeta.ownedNeededText, "2/2", "T-025 respects dual-part requiredCount = 2")

        var invFilter = InventoryFilter()
        invFilter.minPlat = 10
        let highRows = pInv.filteredRows(filter: invFilter, using: pStore, isMastered: { $0 == "Ash Prime" }, activeListingNames: ["Fang Prime Blade"])
        t.checkEqual(highRows.map(\.name), ["Ash Prime Systems Blueprint"], "T-027 minPlat filter keeps >= 10p items")

        invFilter = InventoryFilter()
        invFilter.moreThanOne = true
        invFilter.setCompleteOnly = true
        let multiComplete = pInv.filteredRows(filter: invFilter, using: pStore, isMastered: { $0 == "Ash Prime" }, activeListingNames: ["Fang Prime Blade"])
        t.checkEqual(multiComplete.count, 2, "T-027 >1 owned + set complete returns Fang Prime parts")

        invFilter = InventoryFilter()
        invFilter.listingPlacedOnly = true
        let listedRows = pInv.filteredRows(filter: invFilter, using: pStore, isMastered: { _ in false }, activeListingNames: ["Fang Prime Blade"])
        t.checkEqual(listedRows.map(\.name), ["Fang Prime Blade"], "T-027 listingPlaced filter matches active WFM listing")
        let fTotals = InventoryStore.filteredTotals(listedRows)
        t.checkEqual(fTotals.units, 2, "T-027 filteredTotals counts units")
        t.checkApprox(fTotals.plat, 12.0, tol: 0.01, "T-027 filteredTotals sums plat")
        t.checkEqual(fTotals.ducats, 30, "T-027 filteredTotals sums ducats")

        // T-026: warframe.market order audit (over-listed "!", visible sell/buy totals, hidden count)
        let o1 = MyMarketOrder(id: "o1", itemId: "i1", itemName: "Ash Prime Systems Blueprint", itemSlug: "ash_prime_systems_blueprint",
                               type: "sell", platinum: 40, quantity: 3, perTrade: 1, visible: true, rank: nil, subtype: nil, updatedAt: "")
        let o2 = MyMarketOrder(id: "o2", itemId: "i2", itemName: "Fang Prime Blade", itemSlug: "fang_prime_blade",
                               type: "sell", platinum: 6, quantity: 2, perTrade: 1, visible: true, rank: nil, subtype: nil, updatedAt: "")
        let o3 = MyMarketOrder(id: "o3", itemId: "i3", itemName: "Fang Prime Handle", itemSlug: "fang_prime_handle",
                               type: "sell", platinum: 8, quantity: 1, perTrade: 1, visible: false, rank: nil, subtype: nil, updatedAt: "")
        let o4 = MyMarketOrder(id: "o4", itemId: "i4", itemName: "Wisp Prime Set", itemSlug: "wisp_prime_set",
                               type: "buy", platinum: 50, quantity: 2, perTrade: 1, visible: true, rank: nil, subtype: nil, updatedAt: "")
        let audit = MarketStore.auditOrders([o1, o2, o3, o4], inventoryHasData: true, ownedCount: { pInv.ownedCount(for: $0) })
        t.checkEqual(audit.totalSellListedPlat, 132, "T-026 sums visible sell orders (40*3 + 6*2 = 132p)")
        t.checkEqual(audit.totalBuyListedPlat, 100, "T-026 sums visible buy orders (50*2 = 100p)")
        t.checkEqual(audit.hiddenCount, 1, "T-026 counts hidden orders")
        t.checkEqual(audit.overListedOrderIDs, ["o1"], "T-026 flags sell order with qty 3 > owned 1, ignores buy orders and valid sell orders")

        // T-028: Foundry filters, favourites persistence & crafting tree totals (min parallel vs max sequential build time)
        let fStore = FoundryStore(directory: pDir)
        let wf = MasteryEquipment(name: "Test Prime",
                                  category: "Warframes",
                                  masteryReq: 8,
                                  buildPrice: 25_000,
                                  bpCost: 0,
                                  buildTimeSeconds: 72 * 3600,
                                  isPrime: true,
                                  vaulted: true,
                                  components: [
                                      CraftingComponent(name: "Test Prime Blueprint", count: 1),
                                      CraftingComponent(name: "Test Prime Chassis Blueprint", count: 1, buildTimeSeconds: 12 * 3600, buildPrice: 15_000),
                                      CraftingComponent(name: "Test Prime Neuroptics Blueprint", count: 1, buildTimeSeconds: 12 * 3600, buildPrice: 15_000),
                                      CraftingComponent(name: "Test Prime Systems Blueprint", count: 1, buildTimeSeconds: 12 * 3600, buildPrice: 15_000),
                                      CraftingComponent(name: "Orokin Cell", count: 3)
                                  ],
                                  usedToCraft: ["Super Test Prime"])
        fStore.toggleFavorite("Test Prime")
        t.check(fStore.isFavorite("Test Prime"), "T-028 toggles favourite on")
        let fStoreReloaded = FoundryStore(directory: pDir)
        t.check(fStoreReloaded.isFavorite("Test Prime"), "T-028 persists favourites to disk")
        var fFilter = FoundryFilter(readyToBuildOnly: false, enoughMasteryOnly: true, usedForCraftingOnly: true, favoritesOnly: true, vaultedOnly: true)
        t.check(fStoreReloaded.matchesFoundryFilter(wf, filter: fFilter, playerMR: 10, inventory: pInv), "T-028 matches all Foundry filters at MR 10")
        t.check(!fStoreReloaded.matchesFoundryFilter(wf, filter: fFilter, playerMR: 5, inventory: pInv), "T-028 rejects MR-locked item at MR 5")
        fFilter.readyToBuildOnly = true
        t.check(!fStoreReloaded.matchesFoundryFilter(wf, filter: fFilter, playerMR: 10, inventory: pInv), "T-028 rejects unowned item when readyToBuildOnly is on")

        let cTotals = fStoreReloaded.craftingTotals(for: wf, inventory: pInv)
        t.checkEqual(cTotals.blueprintsNeeded, 4, "T-028 counts 4 missing blueprints/parts")
        t.checkEqual(cTotals.resourcesNeeded, 1, "T-028 counts 1 resource type (Orokin Cell)")
        t.checkEqual(cTotals.totalCredits, 70_000, "T-028 sums main + component build credits (25k + 3*15k)")
        t.checkEqual(cTotals.minBuildTimeSeconds, 84 * 3600, "T-028 min build time runs 12h components in parallel + 72h frame = 84h")
        t.checkEqual(cTotals.maxBuildTimeSeconds, 108 * 3600, "T-028 max build time runs 3*12h sequentially + 72h frame = 108h")
        t.checkEqual(FoundryCraftingTotals.formatDuration(84 * 3600), "3d 12h", "T-028 formats 84h as 3d 12h")

        // T-029: Exact per-part solo completion odds from owned relics (k = 1 and dual-part k = 2)
        // k = 1 with 3 copies of Radiant Rare (0.10): 1 - 0.9^3 = 0.271
        t.checkApprox(RelicPlanner.partCompletionProbability(missingCount: 1, relicDrops: [(0.10, 3)]), 0.271, tol: 1e-6,
                      "T-029 exact k=1 probability (1 - 0.9^3 = 0.271)")
        // k = 2 with 2 copies of Radiant Rare (0.10): 0.10^2 = 0.01
        t.checkApprox(RelicPlanner.partCompletionProbability(missingCount: 2, relicDrops: [(0.10, 2)]), 0.01, tol: 1e-6,
                      "T-029 exact k=2 probability with 2 copies (0.1^2 = 0.01)")
        // k = 2 with 1 copy: impossible -> 0.0
        t.checkApprox(RelicPlanner.partCompletionProbability(missingCount: 2, relicDrops: [(0.50, 1)]), 0.0, tol: 1e-9,
                      "T-029 returns 0 when fewer relics than missing copies")
        // Multi-part Prime odds ranking: Ash (already owns Systems -> 100%) vs Fang (missing 2 Blades, owns 4 Radiant Uncommon relics)
        let fangRelic = Relic(id: "Lith F1", vaulted: false, drops: [
            Drop(rarity: .common, name: "Forma Blueprint"),
            Drop(rarity: .common, name: "Forma Blueprint"),
            Drop(rarity: .common, name: "Forma Blueprint"),
            Drop(rarity: .uncommon, name: "Fang Prime Blade"),
            Drop(rarity: .uncommon, name: "Forma Blueprint"),
            Drop(rarity: .rare, name: "Forma Blueprint")
        ])
        let primeOdds = RelicPlanner.primeCompletionOdds(
            sets: pStore.sets,
            mastered: [],
            refinement: .radiant,
            relicsDropping: { $0 == "Fang Prime Blade" ? [(fangRelic, .uncommon)] : [] },
            ownedItem: { $0 == "Fang Prime Blade" ? 0 : pInv.ownedCount(for: $0) },
            ownedRelic: { $0 == "Lith F1" ? 4 : 0 }
        )
        t.checkEqual(primeOdds.first?.primeSet.id, "Ash Prime", "T-029 ranks 100% ready Ash Prime first")
        let fangOdds = primeOdds.first { $0.primeSet.id == "Fang Prime" }
        // 4 trials with p = 0.20 (normalized 0.20 / 1.0001 ≈ 0.19998): P(X >= 2) = 1 - 0.8^4 - 4*0.2*0.8^3 = 0.1808
        t.checkApprox(fangOdds?.completionProbability ?? -1, 0.1808, tol: 0.002,
                      "T-029 exact dual-part P(X >= 2) for 4 Radiant Uncommon relics ≈ 18.08%")

        // T-030: Export trades & currency history as CSV and JSON
        let trStore = TradeStore(directory: pDir)
        trStore.recordTrade(partner: "TennoBuyer", itemsGiven: ["Ash Prime Set"], platGiven: 0,
                            itemsReceived: [], platReceived: 80, note: "Test sale")
        trStore.recordCurrency(CurrencyReading(credits: 500_000, platinum: 1_200))
        let curCSV = trStore.exportCurrencyCSV()
        t.check(curCSV.contains("Timestamp,Credits,Platinum") && curCSV.contains(",500000,1200"),
                "T-030 exports currency history CSV")
        let jsonData = trStore.exportCombinedJSON()
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let exported = try dec.decode(TradeHistoryExportPayload.self, from: jsonData)
        t.checkEqual(exported.trades.count, 1, "T-030 combined JSON includes trades")
        t.checkEqual(exported.currencyHistory.count, 1, "T-030 combined JSON includes currency history")
        t.checkEqual(exported.currencyHistory.first?.platinum, 1_200, "T-030 JSON round-trips platinum accurately")
    }
}

func runOnlineTests(_ t: TestSuite) async {
    await t.group("Online endpoints (--online)") {
        let urls = [
            "https://api.warframestat.us/wfinfo/prices",
            "https://drops.warframestat.us/data/info.json",
            "https://api.warframe.market/v2/versions"
        ]
        for s in urls {
            var req = URLRequest(url: URL(string: s)!)
            req.setValue("RelicLens/1.4-test", forHTTPHeaderField: "User-Agent")
            let ok = (try? await URLSession.shared.data(for: req)).map { ($0.1 as? HTTPURLResponse)?.statusCode == 200 } ?? false
            t.check(ok, "GET \(s) returned 200")
        }
    }
}
