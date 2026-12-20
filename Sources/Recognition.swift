// Reads text from Warframe screenshots with Apple Vision and matches relic rewards,
// relic grids, inventory/mastery tiles, picked rewards, currency counters, trades and rivens.

import Foundation
import CoreGraphics
import Vision

/// A line of text read off the screen. `rect` is normalised (0–1) with a TOP-LEFT origin,
/// relative to the whole captured image (the Warframe window).
struct OCRLine: Sendable, Equatable {
    let text: String
    let rect: CGRect
}

struct RewardMatch: Identifiable, Sendable {
    let id = UUID()
    let item: RewardItem
    let rect: CGRect
    let score: Double
}

enum OCR {
    /// Reads text with Apple's on-device Vision framework. For fissure rewards only the
    /// middle band of the screen is read; fullScreen reads the whole window.
    static func recognize(_ source: CGImage, customWords: [String], fullScreen: Bool = false,
                          fast: Bool = false, maxWidth: Int? = nil,
                          languages: [String] = ["en-US"]) throws -> [OCRLine] {
        var image = source
        if let mw = maxWidth, source.width > mw, let small = downscale(source, width: mw) {
            image = small
        }
        let top: CGFloat = fullScreen ? 0 : 0.10
        let bottom: CGFloat = fullScreen ? 1 : 0.84
        let W = image.width
        let H = image.height
        let aspect = H > 0 ? CGFloat(W) / CGFloat(H) : 1.6
        let cropRect = CGRect(x: 0, y: Int(CGFloat(H) * top), width: W, height: Int(CGFloat(H) * (bottom - top)))
        let crop = fullScreen ? image : (image.cropping(to: cropRect) ?? image)
        let usedTop: CGFloat = crop === image ? 0 : top
        let usedSpan: CGFloat = crop === image ? 1 : (bottom - top)

        let req = VNRecognizeTextRequest()
        req.recognitionLevel = fast ? .fast : .accurate
        req.usesLanguageCorrection = !fast
        req.recognitionLanguages = languages.isEmpty ? ["en-US"] : languages
        if aspect > 2.1 {
            req.minimumTextHeight = fast ? 0.0045 : 0.006
        } else {
            req.minimumTextHeight = fast ? 0.006 : 0.008
        }
        if !fast, !customWords.isEmpty { req.customWords = customWords }

        try VNImageRequestHandler(cgImage: crop, options: [:]).perform([req])
        let obs = req.results ?? []

        return obs.compactMap { o in
            guard let s = o.topCandidates(1).first?.string else { return nil }
            let bb = o.boundingBox                      // bottom-left origin, normalised to the crop
            let yTopInCrop = 1 - (bb.origin.y + bb.size.height)
            let r = CGRect(x: bb.origin.x,
                           y: usedTop + yTopInCrop * usedSpan,
                           width: bb.size.width,
                           height: bb.size.height * usedSpan)
            return OCRLine(text: s, rect: r)
        }
    }

    static func downscale(_ img: CGImage, width: Int) -> CGImage? {
        let height = max(1, Int(Double(img.height) * Double(width) / Double(img.width)))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }
}

/// A tiny greyscale fingerprint of the screen, used to skip work when nothing has changed.
enum Thumb {
    static let w = 32
    static let h = 20

    static func make(_ img: CGImage) -> [UInt8] {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        ctx.interpolationQuality = .low
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return [] }
        let stride = ctx.bytesPerRow
        let p = data.bindMemory(to: UInt8.self, capacity: stride * h)
        var out = [UInt8]()
        out.reserveCapacity(w * h)
        for y in 0..<h {
            for x in 0..<w { out.append(p[y * stride + x]) }
        }
        return out
    }

    /// Mean absolute difference, 0–255.
    static func diff(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 255 }
        var total = 0
        for i in 0..<a.count { total += abs(Int(a[i]) - Int(b[i])) }
        return Double(total) / Double(a.count)
    }
}

enum Matcher {
    /// Upper-cases, strips punctuation, fixes common OCR digit/letter swaps on Latin text,
    /// and preserves non-ASCII letters so localized game languages match cleanly too.
    static func norm(_ s: String) -> [UInt8] {
        var out: [UInt8] = []
        var lastSpace = true
        for scalar in s.uppercased().unicodeScalars {
            if scalar.isASCII {
                var c = UInt8(scalar.value)
                switch c {
                case 48: c = 79   // 0 -> O
                case 49: c = 73   // 1 -> I
                case 53: c = 83   // 5 -> S
                case 56: c = 66   // 8 -> B
                default: break
                }
                if c >= 65 && c <= 90 {
                    out.append(c)
                    lastSpace = false
                } else if !lastSpace {
                    out.append(32)
                    lastSpace = true
                }
            } else if CharacterSet.letters.contains(scalar) {
                for b in String(scalar).utf8 { out.append(b) }
                lastSpace = false
            } else if !lastSpace {
                out.append(32)
                lastSpace = true
            }
        }
        if out.last == 32 { out.removeLast() }
        return out
    }

    static func lev(_ a: [UInt8], _ b: [UInt8]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            let ai = a[i - 1]
            for j in 1...b.count {
                let cost = ai == b[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }

    static func bestName(_ n: [UInt8], _ index: [IndexEntry]) -> (name: String, score: Double)? {
        var bestName: String?
        var bestScore = -1.0
        for e in index {
            let maxLen = max(n.count, e.norm.count)
            if maxLen == 0 || abs(n.count - e.norm.count) > maxLen / 4 { continue }
            let s = 1 - Double(lev(n, e.norm)) / Double(maxLen)
            if s > bestScore {
                bestScore = s
                bestName = e.name
            }
        }
        guard let bestName else { return nil }
        return (bestName, bestScore)
    }

    /// Groups text into columns (one per reward card), then tries 1–3 stacked lines in each
    /// column against every known relic reward name. `aspectRatio` scales column width for
    /// ultrawide (21:9, 32:9) displays where cards occupy a narrower fraction of the window.
    static func match(lines: [OCRLine], index: [IndexEntry], items: [String: RewardItem],
                      aspectRatio: CGFloat = 1.6) -> [RewardMatch] {
        let usable = lines.filter { $0.text.count >= 2 }
        let colTol: CGFloat = aspectRatio > 2.0 ? max(0.022, 0.04 * (1.78 / aspectRatio)) : 0.04
        var clusters: [[OCRLine]] = []
        for l in usable.sorted(by: { $0.rect.midX < $1.rect.midX }) {
            if let i = clusters.lastIndex(where: { c in
                let mean = c.reduce(CGFloat(0)) { $0 + $1.rect.midX } / CGFloat(c.count)
                return abs(mean - l.rect.midX) < colTol
            }) {
                clusters[i].append(l)
            } else {
                clusters.append([l])
            }
        }

        var results: [RewardMatch] = []
        for c in clusters {
            let col = c.sorted { $0.rect.minY < $1.rect.minY }
            var best: RewardMatch?
            for i in 0..<col.count {
                var text = ""
                var rect = CGRect.null
                for k in i..<min(i + 3, col.count) {
                    if k > i {
                        let gap = col[k].rect.minY - col[k - 1].rect.maxY
                        if gap > max(col[k - 1].rect.height, 0.01) * 2.5 { break }
                    }
                    text += (text.isEmpty ? "" : " ") + col[k].text
                    rect = rect.union(col[k].rect)
                    let n = norm(text)
                    if n.count < 6 { continue }
                    if let m = bestName(n, index), m.score >= 0.78,
                       best == nil || m.score > best!.score,
                       let item = items[m.name] {
                        best = RewardMatch(item: item, rect: rect, score: m.score)
                    }
                }
            }
            if let b = best { results.append(b) }
        }

        let top = results.sorted { $0.score > $1.score }.prefix(4)
        return top.sorted { $0.rect.midX < $1.rect.midX }
    }
}

/// A relic name found on screen (relic selection screen, Void Relics menu, tooltips).
struct RelicHit: Sendable, Equatable {
    let relicID: String
    let refinement: Refinement?
    let count: Int              // stack badge (`×13`, `x6`), or 1 when unbadged
    let rect: CGRect

    init(relicID: String, refinement: Refinement?, count: Int = 1, rect: CGRect) {
        self.relicID = relicID
        self.refinement = refinement
        self.count = count
        self.rect = rect
    }
}

/// Finds relic names such as "AXI A1 RELIC [RADIANT]" in text read from the screen.
enum RelicMatcher {
    static let eras: [String: String] = [
        "LITH": "Lith", "MESO": "Meso", "NEO": "Neo", "AXI": "Axi",
        "VANGUARD": "Vanguard", "REQUIEM": "Requiem"
    ]
    static let eraWords = [
        "Lith", "Meso", "Neo", "Axi", "Vanguard", "Requiem", "Eterna",
        "Relic", "Intact", "Exceptional", "Flawless", "Radiant"
    ]
    /// Words that indicate a relic screen is open in LiveScanner's fast probe (English + localized).
    static let probeWords = [
        "RELIC", "RELIQUE", "RELIKT", "RELIQUIA", "RELÍQUIA", "RELIKWIA",
        "РЕЛИКВИЯ", "РЕЛІКВІЯ", "성유물", "遗物", "遺物", "レリック"
    ]

    private static let localizedRefinements: [String: Refinement] = [
        "INTACT": .intact, "INTAKTE": .intact, "INTACTE": .intact, "INTACTA": .intact, "NIENARUSZONA": .intact,
        "EXCEPTIONAL": .exceptional, "AUSSERGEWÖHNLICH": .exceptional, "EXCEPTIONNELLE": .exceptional, "EXCEPCIONAL": .exceptional,
        "FLAWLESS": .flawless, "MAKellos".uppercased(): .flawless, "ÉCLATANTE": .flawless, "IMPECABLE": .flawless,
        "RADIANT": .radiant, "STRAHLEND": .radiant, "RADIANTE": .radiant, "PROMIENNA": .radiant
    ]

    static func containsProbeKeyword(_ text: String) -> Bool {
        let up = text.uppercased()
        return probeWords.contains { up.contains($0) }
    }

    static func tokens(_ s: String) -> [String] {
        let cleaned = String(s.uppercased().map { c -> Character in
            (c.isLetter || c.isNumber) ? c : " "
        })
        return cleaned.split(separator: " ").map(String.init)
    }

    static func era(for token: String) -> String? {
        let fixed = String(token.map { c -> Character in
            switch c {
            case "1": return "I"
            case "0": return "O"
            case "5": return "S"
            default: return c
            }
        })
        if let e = eras[fixed] { return e }
        for (k, v) in eras where k.count >= 4 {
            if Matcher.lev(Array(k.utf8), Array(fixed.utf8)) <= 1 { return v }
        }
        return nil
    }

    static func code(from token: String, era: String) -> String? {
        if era == "Requiem" {
            if token == "ETERNA" || Matcher.lev(Array("ETERNA".utf8), Array(token.utf8)) <= 1 {
                return "Eterna"
            }
            let r = String(token.map { c -> Character in
                (c == "1" || c == "L") ? "I" : c
            })
            return ["I", "II", "III", "IV"].contains(r) ? r : nil
        }
        guard token.count >= 2, token.count <= 4, var letter = token.first else { return nil }
        switch letter {
        case "0": letter = "O"
        case "8": letter = "B"
        case "5": letter = "S"
        case "1": letter = "I"
        default: break
        }
        guard letter.isASCII && letter.isLetter else { return nil }
        let rest = String(token.dropFirst().map { c -> Character in
            switch c {
            case "I", "L", "|": return "1"
            case "O", "D", "Q": return "0"
            case "S": return "5"
            case "B": return "8"
            case "Z": return "2"
            default: return c
            }
        })
        guard !rest.isEmpty, rest.allSatisfy({ $0.isNumber }) else { return nil }
        return "\(letter)\(rest)"
    }

    static func refinement(in toks: [String]) -> Refinement? {
        for t in toks {
            if let r = localizedRefinements[t] { return r }
        }
        return nil
    }

    static func match(lines: [OCRLine], relicIDs: Set<String>) -> [RelicHit] {
        let countBadges: [(count: Int, rect: CGRect)] = lines.compactMap { l in
            guard let c = InventoryMatcher.parseCountBadge(l.text) else { return nil }
            return (c, l.rect)
        }

        var hits: [RelicHit] = []
        for l in lines {
            let toks = tokens(l.text)
            guard toks.count >= 2 else { continue }
            for i in 0..<(toks.count - 1) {
                guard let e = era(for: toks[i]) else { continue }
                // OCR sometimes splits the code: "Lith S1 8" for S18, or "Lith S 18".
                // If the next word is only digits and joining gives a real relic, prefer that,
                // so S18 isn't mistaken for S1.
                var ids: [String] = []
                if e != "Requiem", i + 2 < toks.count, toks[i + 2].allSatisfy({ $0.isNumber }),
                   let joined = code(from: toks[i + 1] + toks[i + 2], era: e) {
                    ids.append("\(e) \(joined)")
                }
                if let c = code(from: toks[i + 1], era: e) { ids.append("\(e) \(c)") }
                guard let id = ids.first(where: { relicIDs.contains($0) }) else { continue }
                var ref = refinement(in: toks)
                if ref == nil {
                    for n in lines where abs(n.rect.midX - l.rect.midX) < 0.06 && abs(n.rect.minY - l.rect.minY) < 0.05 {
                        if let r = refinement(in: tokens(n.text)) { ref = r; break }
                    }
                }
                // Pair any `×N` / `xN` stack count badge in the upper-left corner of this relic tile.
                var stackCount = 1
                if let badge = countBadges.min(by: {
                    hypot($0.rect.midX - l.rect.midX, $0.rect.midY - l.rect.minY)
                        < hypot($1.rect.midX - l.rect.midX, $1.rect.midY - l.rect.minY)
                }) {
                    let dx = badge.rect.midX - l.rect.midX
                    let dy = l.rect.minY - badge.rect.minY
                    if dx >= -0.085 && dx <= 0.055 && dy >= 0.02 && dy <= 0.17 {
                        stackCount = badge.count
                    }
                }
                let dup = hits.contains { $0.relicID == id && abs($0.rect.midX - l.rect.midX) < 0.03 && abs($0.rect.midY - l.rect.midY) < 0.03 }
                if !dup { hits.append(RelicHit(relicID: id, refinement: ref, count: stackCount, rect: l.rect)) }
            }
        }
        return hits
    }
}

// MARK: - Picked fissure reward detection (Phase 2)

enum RewardPickMatcher {
    /// Identifies which reward card on the fissure reward screen the player selected.
    /// In solo runs with 1 card, that card is always awarded. In squads, Warframe displays
    /// each player's name above the card they clicked; if `playerIGN` is known, we match it
    /// to the nearest reward column.
    static func detectPicked(lines: [OCRLine], matches: [RewardMatch], playerIGN: String?) -> RewardMatch? {
        guard !matches.isEmpty else { return nil }
        if matches.count == 1 { return matches[0] }

        let ign = (playerIGN ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if ign.count >= 3 {
            let ignNorm = Matcher.norm(ign)
            let ignUpper = ign.uppercased()
            var bestMatch: (RewardMatch, Double)?
            for l in lines {
                // Player name tags sit above the item name on the reward card.
                guard l.rect.minY >= 0.06 && l.rect.minY <= 0.52 else { continue }
                let up = l.text.uppercased()
                var score = 0.0
                if up.contains(ignUpper) {
                    score = 1.0
                } else {
                    let ln = Matcher.norm(l.text)
                    let maxLen = max(ln.count, ignNorm.count)
                    if maxLen >= 3 {
                        score = 1.0 - Double(Matcher.lev(ln, ignNorm)) / Double(maxLen)
                    }
                }
                guard score >= 0.72 else { continue }
                if let card = matches.min(by: { abs($0.rect.midX - l.rect.midX) < abs($1.rect.midX - l.rect.midX) }),
                   abs(card.rect.midX - l.rect.midX) < 0.11,
                   l.rect.minY < card.rect.minY + 0.02 {
                    if bestMatch == nil || score > bestMatch!.1 {
                        bestMatch = (card, score)
                    }
                }
            }
            if let found = bestMatch { return found.0 }
        }
        return nil
    }
}

// MARK: - Inventory & Profile Mastery grid scanner (Phases 2 & 6)

struct ScannedGridItem: Sendable, Equatable, Identifiable {
    var id: String { "\(name)@\(Int(rect.midX * 1000))x\(Int(rect.midY * 1000))" }
    let name: String
    let count: Int
    var isMastered: Bool
    var detectedRank: Int?      // partial rank (1..29 or 30..39) on Profile → Equipment tiles
    let rect: CGRect
    let score: Double

    init(name: String, count: Int, isMastered: Bool, detectedRank: Int? = nil, rect: CGRect, score: Double) {
        self.name = name
        self.count = count
        self.isMastered = isMastered
        self.detectedRank = detectedRank
        self.rect = rect
        self.score = score
    }
}

/// Reads Warframe's Show Profile summary header (total Mastery XP, current MR, XP to next rank,
/// and the `COMPLETED 406/802` Equipment counter).
struct ProfileHeaderReading: Sendable, Equatable {
    let masteryRank: Int?
    let totalMasteryXP: Int?
    let xpToNextRank: Int?
    let completedCount: Int?
    let profileTotalCount: Int?

    init(masteryRank: Int?, totalMasteryXP: Int?, xpToNextRank: Int?,
         completedCount: Int? = nil, profileTotalCount: Int? = nil) {
        self.masteryRank = masteryRank
        self.totalMasteryXP = totalMasteryXP
        self.xpToNextRank = xpToNextRank
        self.completedCount = completedCount
        self.profileTotalCount = profileTotalCount
    }
}

enum ProfileInspector {
    /// Extracts total Mastery XP, Mastery Rank, and `COMPLETED N/M` from Warframe's Show Profile screens.
    static func parseHeader(lines: [OCRLine]) -> ProfileHeaderReading? {
        var mr: Int?
        var totalXP: Int?
        var nextXP: Int?
        var completed: Int?
        var profileTotal: Int?

        let sorted = lines.sorted { $0.rect.minY < $1.rect.minY }
        for (idx, l) in sorted.enumerated() {
            let up = l.text.uppercased()
            if up.contains("TOTAL MASTERY") || up.contains("MASTERY:") {
                if let n = firstLargeInt(in: up) ?? neighborInt(sorted, around: idx) {
                    if n >= 2_500 && n <= 10_000_000 { totalXP = n }
                }
            } else if up.contains("NEXT RANK") {
                if let n = firstLargeInt(in: up) ?? neighborInt(sorted, around: idx) {
                    if n >= 1 && n <= 500_000 { nextXP = n }
                }
            } else if up.contains("MASTERY RANK") {
                let digits = up.replacingOccurrences(of: "MASTERY RANK", with: "")
                if let n = firstLargeInt(in: digits), (1...60).contains(n) {
                    mr = n
                }
            } else if up.contains("COMPLETED") {
                if let frac = parseFraction(in: up) ?? neighborFraction(sorted, around: idx),
                   frac.total >= 50 && frac.total <= 2_500 && frac.done <= frac.total {
                    completed = frac.done
                    profileTotal = frac.total
                }
            }
        }
        if mr == nil && totalXP == nil && nextXP == nil && completed == nil { return nil }
        return ProfileHeaderReading(masteryRank: mr, totalMasteryXP: totalXP, xpToNextRank: nextXP,
                                    completedCount: completed, profileTotalCount: profileTotal)
    }

    /// On Warframe's `Show Profile → Equipment` grid, every mastered tile prints `MAX RANK`
    /// directly underneath the item name, partially leveled tiles print `RANK N` directly
    /// underneath the item name, and unowned/unmastered grey tiles have nothing underneath.
    /// If the mouse happens to hover over a tile, Warframe replaces `MAX RANK` with
    /// `Used X% / XP N,NNN,NNN`; an `XP >= 900,000` line directly underneath a Rank-30 item
    /// is also guaranteed maxed (Warframes/Companions need 900k XP, weapons need 450k XP).
    static func enrichProfileMastery(items: [ScannedGridItem], lines: [OCRLine], image: CGImage?) -> [ScannedGridItem] {
        _ = image
        guard !items.isEmpty else { return [] }

        let rankBadges: [(rank: Int, rect: CGRect)] = lines.compactMap { l in
            guard l.rect.minY >= 0.12 && l.rect.minY <= 0.93 else { return nil }
            guard let r = InventoryMatcher.parseRankLine(l.text) else { return nil }
            return (r, l.rect)
        }

        let hoveredXP: [(xp: Int, rect: CGRect)] = lines.compactMap { l in
            guard l.rect.minY >= 0.12 && l.rect.minY <= 0.93 else { return nil }
            let up = l.text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard up.hasPrefix("XP "), let val = firstLargeInt(in: up), val >= 900_000 else { return nil }
            return (val, l.rect)
        }

        return items.map { item in
            var copy = item
            if !copy.isMastered {
                if let rb = rankBadges.first(where: {
                    abs($0.rect.midX - item.rect.midX) < 0.055
                        && $0.rect.minY >= item.rect.minY + 0.004
                        && $0.rect.minY - item.rect.maxY <= 0.035
                }) {
                    copy.detectedRank = rb.rank
                    if rb.rank >= 30 { copy.isMastered = true }
                } else if !MasteryMath.isRank40Equipment(item.name),
                          hoveredXP.contains(where: {
                              abs($0.rect.midX - item.rect.midX) < 0.055
                                  && $0.rect.minY >= item.rect.maxY + 0.015
                                  && $0.rect.minY - item.rect.maxY <= 0.11
                          }) {
                    copy.isMastered = true
                }
            }
            return copy
        }
    }

    private static func parseFraction(in text: String) -> (done: Int, total: Int)? {
        let cleaned = text.replacingOccurrences(of: ",", with: "")
        let parts = cleaned.split(separator: "/")
        guard parts.count == 2 else { return nil }
        let leftDigits = parts[0].reversed().prefix(while: { $0.isASCII && $0.isNumber }).reversed()
        let rightDigits = parts[1].prefix(while: { $0.isASCII && $0.isNumber })
        guard let done = Int(String(leftDigits)), let total = Int(String(rightDigits)), total > 0 else {
            return nil
        }
        return (done, total)
    }

    private static func neighborFraction(_ lines: [OCRLine], around index: Int) -> (done: Int, total: Int)? {
        let base = lines[index].rect
        for j in max(0, index - 3)...min(lines.count - 1, index + 3) where j != index {
            let r = lines[j].rect
            if abs(r.midX - base.midX) < 0.25 && abs(r.minY - base.minY) < 0.04 {
                if let f = parseFraction(in: lines[j].text) { return f }
            }
        }
        return nil
    }

    private static func firstLargeInt(in text: String) -> Int? {
        let cleaned = text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
        var cur = ""
        for ch in cleaned {
            if ch.isASCII && ch.isNumber {
                cur.append(ch)
            } else if !cur.isEmpty {
                if let n = Int(cur) { return n }
                cur = ""
            }
        }
        return cur.isEmpty ? nil : Int(cur)
    }

    private static func neighborInt(_ lines: [OCRLine], around index: Int) -> Int? {
        let base = lines[index].rect
        for j in max(0, index - 2)...min(lines.count - 1, index + 2) where j != index {
            let r = lines[j].rect
            if abs(r.midX - base.midX) < 0.22 && abs(r.minY - base.minY) < 0.06 {
                if let n = firstLargeInt(in: lines[j].text) { return n }
            }
        }
        return nil
    }
}

enum InventoryMatcher {
    private static let chromeWords: Set<String> = [
        "SEARCH", "SELL", "EXIT", "NAME", "COUNT", "PRICE", "OWNED", "PRIME PARTS",
        "INVENTORY", "ONLY SELLABLE", "COLLECTED", "RADIANT", "EQUIP", "VISIT VARZIA",
        "PROFILE", "EQUIPMENT", "STATS", "SYNDICATES", "CHALLENGES", "WISHLIST",
        "MOST USED", "COMPLETED", "CO ALL", "ALL", "SORT BY: NAME", "SORT BY: PROGRESS",
        "SORT BY: USAGE", "CHANGE HONORIA"
    ]

    /// Parses a count badge such as "×13", "x6", "X 4" or "12 Owned".
    static func parseCountBadge(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 10 else { return nil }
        let chars = Array(trimmed)
        if let first = chars.first, first == "×" || first == "x" || first == "X" || first == "✕" {
            let digits = String(chars.dropFirst()).trimmingCharacters(in: .whitespaces)
            if let n = Int(digits), n >= 1, n <= 9999 { return n }
        }
        let upper = trimmed.uppercased()
        if upper.hasSuffix(" OWNED") {
            let numPart = upper.replacingOccurrences(of: " OWNED", with: "").trimmingCharacters(in: .whitespaces)
            if let n = Int(numPart), n >= 1, n <= 9999 { return n }
        }
        return nil
    }

    static func isMasteryBadge(_ text: String) -> Bool {
        let up = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if up == "MASTERED" || up == "MAX" || up == "MAX RANK" || up == "RANK 30" || up == "RANK 40" {
            return true
        }
        return false
    }

    /// Parses a partial rank line such as "RANK 18" on Show Profile → Equipment tiles.
    static func parseRankLine(_ text: String) -> Int? {
        let up = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard up.hasPrefix("RANK ") else { return nil }
        let numStr = up.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard let n = Int(numStr), (1...40).contains(n) else { return nil }
        return n
    }

    /// Reads an in-game Inventory or Profile → Equipment grid screenshot into matched items,
    /// stack counts (default 1 when a tile has no `×N` badge), and mastery flags.
    static func matchGrid(lines: [OCRLine], index: [IndexEntry]) -> [ScannedGridItem] {
        guard !lines.isEmpty, !index.isEmpty else { return [] }

        var countBadges: [(count: Int, rect: CGRect)] = []
        var masteryRects: [CGRect] = []
        var labelLines: [OCRLine] = []

        for l in lines {
            // Skip top currency bar and bottom button bar.
            if l.rect.minY < 0.13 || l.rect.minY > 0.93 { continue }
            if let c = parseCountBadge(l.text) {
                countBadges.append((c, l.rect))
                continue
            }
            if isMasteryBadge(l.text) {
                masteryRects.append(l.rect)
                continue
            }
            if parseRankLine(l.text) != nil { continue }
            let up = l.text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if up.count < 2 || chromeWords.contains(up) || up.hasPrefix("SORT BY") { continue }
            if up.allSatisfy({ $0.isNumber || $0 == "," || $0 == "." || $0 == "/" || $0 == "%" }) { continue }
            labelLines.append(l)
        }

        // Sort top-to-bottom, left-to-right, and combine 1–2 stacked lines belonging to the same tile label.
        let sorted = labelLines.sorted {
            abs($0.rect.minY - $1.rect.minY) > 0.025 ? $0.rect.minY < $1.rect.minY : $0.rect.midX < $1.rect.midX
        }
        var used = Set<Int>()
        var found: [ScannedGridItem] = []

        for i in 0..<sorted.count where !used.contains(i) {
            let first = sorted[i]
            // Look for an immediately stacked second line on the same tile (e.g. "Blueprint").
            var candidates: [(text: String, rect: CGRect, indices: [Int])] = [(first.text, first.rect, [i])]
            // Vision OCR occasionally prepends a 1-char icon artifact before a name (e.g. "A VERITUX").
            let trimmedFirst = first.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let sp = trimmedFirst.firstIndex(of: " "),
               trimmedFirst.distance(from: trimmedFirst.startIndex, to: sp) == 1 {
                let tail = String(trimmedFirst[trimmedFirst.index(after: sp)...]).trimmingCharacters(in: .whitespaces)
                if Matcher.norm(tail).count >= 4 {
                    candidates.append((tail, first.rect, [i]))
                }
            }
            if let j = (0..<sorted.count).first(where: { k in
                k != i && !used.contains(k)
                    && abs(sorted[k].rect.midX - first.rect.midX) < 0.045
                    && sorted[k].rect.minY >= first.rect.maxY - 0.006
                    && sorted[k].rect.minY - first.rect.maxY < 0.038
            }) {
                let combinedRect = first.rect.union(sorted[j].rect)
                candidates.insert(("\(first.text) \(sorted[j].text)", combinedRect, [i, j]), at: 0)
            }

            var bestHit: (name: String, score: Double, rect: CGRect, indices: [Int])?
            for cand in candidates {
                let n = Matcher.norm(cand.text)
                guard n.count >= 2 else { continue }
                // Short equipment names (Bo, Ash, Mag, Lex, Volt, Soma) require an exact match so
                // stray 2–4 letter OCR noise never creates false positives.
                let minScore: Double = n.count <= 4 ? 1.0 : (n.count == 5 ? 0.85 : 0.78)
                if let m = Matcher.bestName(n, index), m.score >= minScore {
                    // Prefer the multi-line match whenever its score is competitive (e.g. "... Blueprint").
                    let adjusted = cand.indices.count > 1 ? m.score + 0.015 : m.score
                    if bestHit == nil || adjusted > bestHit!.score {
                        bestHit = (m.name, m.score, cand.rect, cand.indices)
                    }
                }
            }

            guard let hit = bestHit else { continue }
            for idx in hit.indices { used.insert(idx) }

            // Pair with the nearest count badge in the upper-left area of this tile.
            // Verified on 3600x2338 captures: label at (x=0.43, y=0.28) has badge at (x=0.40, y=0.17).
            var count = 1
            if let badge = countBadges.min(by: {
                hypot($0.rect.midX - hit.rect.midX, $0.rect.midY - hit.rect.minY)
                    < hypot($1.rect.midX - hit.rect.midX, $1.rect.midY - hit.rect.minY)
            }) {
                let dx = badge.rect.midX - hit.rect.midX
                let dy = hit.rect.minY - badge.rect.minY
                if dx >= -0.085 && dx <= 0.055 && dy >= 0.02 && dy <= 0.17 {
                    count = badge.count
                }
            }

            // On Show Profile → Equipment, `MAX RANK` sits directly below its item name
            // (verified on 3600x2338: name at y=0.47, MAX RANK at y=0.49, row pitch 0.16).
            // Strict vertical matching ensures adjacent rows can never bleed onto grey tiles.
            let mastered = masteryRects.contains { mr in
                abs(mr.midX - hit.rect.midX) < 0.055
                    && mr.minY >= hit.rect.minY + 0.004
                    && mr.minY - hit.rect.maxY <= 0.035
            }

            let dup = found.contains {
                $0.name == hit.name && abs($0.rect.midX - hit.rect.midX) < 0.04 && abs($0.rect.midY - hit.rect.midY) < 0.05
            }
            if !dup {
                found.append(ScannedGridItem(name: hit.name, count: count, isMastered: mastered,
                                             rect: hit.rect, score: hit.score))
            }
        }
        return found
    }
}

// MARK: - Top-right Credits & Platinum counter reader (Phase 4)

struct CurrencyReading: Sendable, Equatable {
    let credits: Int
    let platinum: Int
}

enum CurrencyMatcher {
    /// Parses Warframe's top-right Credits and Platinum counters from menu OCR lines.
    /// Verified against real captures: `[x 0.79 y 0.05] T 9,328,825` and `[x 0.84 y 0.04] + 791`,
    /// while skipping Void Traces fractions (`€ 285 / 1,350`).
    static func parse(lines: [OCRLine]) -> CurrencyReading? {
        let topRight = lines
            .filter { $0.rect.midX >= 0.62 && $0.rect.minY <= 0.09 && !$0.text.contains("/") }
            .sorted { $0.rect.midX < $1.rect.midX }

        var numbers: [Int] = []
        for l in topRight {
            // Extract digit groups separated by commas (e.g. "9,328,825" or "791").
            let stripped = l.text.replacingOccurrences(of: ",", with: "")
            var current = ""
            for ch in stripped {
                if ch.isASCII && ch.isNumber {
                    current.append(ch)
                } else if !current.isEmpty {
                    if let n = Int(current) { numbers.append(n) }
                    current = ""
                }
            }
            if !current.isEmpty, let n = Int(current) { numbers.append(n) }
        }
        guard numbers.count >= 2 else { return nil }
        return CurrencyReading(credits: numbers[0], platinum: numbers[1])
    }
}

// MARK: - Trade window & confirmation reader (Phase 4)

struct DetectedTrade: Sendable, Equatable {
    let partner: String?
    let itemsOffered: [String]
    let platOffered: Int
    let itemsReceived: [String]
    let platReceived: Int
    let isConfirmationPrompt: Bool
}

enum TradeScreenMatcher {
    private static let anchorPhrases = [
        "ACCEPT TRADE", "TRADE OFFER", "TRADING WITH", "WAITING FOR PLAYER", "TRADE TAX"
    ]

    static func detect(lines: [OCRLine], index: [IndexEntry]) -> DetectedTrade? {
        let upperLines = lines.map { ($0, $0.text.uppercased()) }
        let hasAnchor = upperLines.contains { _, up in anchorPhrases.contains(where: { up.contains($0) }) }
        guard hasAnchor else { return nil }

        let isConfirm = upperLines.contains { _, up in
            up.contains("ACCEPT TRADE") || up.contains("ARE YOU SURE") || up.contains("CONFIRM")
        }

        var partner: String?
        for (_, up) in upperLines {
            if let range = up.range(of: "TRADING WITH ") {
                let raw = String(up[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !raw.isEmpty { partner = raw; break }
            }
        }

        // Split screen vertically or horizontally: in Warframe's trade screen, your offer sits
        // in the top/left section and the partner's offer sits in the bottom/right section.
        var offeredItems: [String] = []
        var receivedItems: [String] = []
        var offeredPlat = 0
        var receivedPlat = 0

        for (l, up) in upperLines {
            guard l.rect.minY > 0.12 && l.rect.minY < 0.90 else { continue }
            let isPartnerSide = l.rect.minY >= 0.50

            if up.contains("PLATINUM") || up.hasSuffix(" P") {
                let digits = up.filter { $0.isASCII && $0.isNumber }
                if let p = Int(digits), p > 0, p <= 100_000 {
                    if isPartnerSide { receivedPlat = max(receivedPlat, p) }
                    else { offeredPlat = max(offeredPlat, p) }
                    continue
                }
            }

            let n = Matcher.norm(l.text)
            guard n.count >= 6 else { continue }
            if let m = Matcher.bestName(n, index), m.score >= 0.80 {
                if isPartnerSide {
                    if !receivedItems.contains(m.name) { receivedItems.append(m.name) }
                } else {
                    if !offeredItems.contains(m.name) { offeredItems.append(m.name) }
                }
            }
        }

        if offeredItems.isEmpty && receivedItems.isEmpty && offeredPlat == 0 && receivedPlat == 0 && !isConfirm {
            return nil
        }
        return DetectedTrade(partner: partner, itemsOffered: offeredItems, platOffered: offeredPlat,
                             itemsReceived: receivedItems, platReceived: receivedPlat,
                             isConfirmationPrompt: isConfirm)
    }
}

// MARK: - Riven card & reroll comparison reader (Phase 5)

struct ParsedRivenStat: Sendable, Equatable {
    let value: Double
    let rawText: String
    let attributeSlug: String?
    let isNegative: Bool
}

struct ParsedRivenCard: Sendable, Equatable {
    let weaponName: String
    let weaponSlug: String
    let rivenName: String?
    let stats: [ParsedRivenStat]
    let masteryRank: Int?
    let rerolls: Int?
}

struct RivenScanResult: Sendable, Equatable {
    let primary: ParsedRivenCard
    /// Non-nil when Warframe's Riven Reroll screen shows old (primary/left) vs new (secondary/right).
    let rerollCandidate: ParsedRivenCard?
}

struct RivenWeaponRef: Sendable, Equatable {
    let name: String
    let slug: String
    let disposition: Double
    let rivenType: String
}

struct RivenAttrRef: Sendable, Equatable {
    let name: String
    let slug: String
    let prefix: String
    let suffix: String
    let positiveIsNegative: Bool
}

enum RivenMatcher {
    /// Parses a single Riven card or a side-by-side Riven Reroll comparison screen.
    static func parse(lines: [OCRLine], weapons: [RivenWeaponRef], attributes: [RivenAttrRef]) -> RivenScanResult? {
        guard !lines.isEmpty, !weapons.isEmpty else { return nil }
        let fullText = lines.map(\.text).joined(separator: " ").uppercased()

        // Find the weapon name (prefer longest match so "Braton Vandal" or "Torid" matches accurately).
        let sortedWeapons = weapons.sorted { $0.name.count > $1.name.count }
        guard let weapon = sortedWeapons.first(where: { fullText.contains($0.name.uppercased()) }) else {
            return nil
        }

        // Extract stat lines across the screen. If there are stat clusters on both left (< 0.50)
        // and right (>= 0.50), it's a side-by-side Riven Reroll comparison screen.
        let statCandidates = lines.compactMap { l -> (OCRLine, ParsedRivenStat)? in
            guard let st = parseStatLine(l.text, attributes: attributes) else { return nil }
            return (l, st)
        }
        guard statCandidates.count >= 2 else { return nil }

        let leftStats = statCandidates.filter { $0.0.rect.midX < 0.50 }.sorted { $0.0.rect.minY < $1.0.rect.minY }.map(\.1)
        let rightStats = statCandidates.filter { $0.0.rect.midX >= 0.50 }.sorted { $0.0.rect.minY < $1.0.rect.minY }.map(\.1)

        let mr = parseMastery(lines: lines)
        let rolls = parseRerolls(lines: lines)
        let title = parseRivenTitle(lines: lines, weaponName: weapon.name)

        if leftStats.count >= 2 && rightStats.count >= 2 {
            let oldCard = ParsedRivenCard(weaponName: weapon.name, weaponSlug: weapon.slug, rivenName: title,
                                          stats: Array(leftStats.prefix(4)), masteryRank: mr, rerolls: rolls)
            let newCard = ParsedRivenCard(weaponName: weapon.name, weaponSlug: weapon.slug, rivenName: title,
                                          stats: Array(rightStats.prefix(4)), masteryRank: mr, rerolls: rolls.map { $0 + 1 })
            return RivenScanResult(primary: oldCard, rerollCandidate: newCard)
        }

        let orderedStats = statCandidates.sorted { $0.0.rect.minY < $1.0.rect.minY }.map(\.1)
        let card = ParsedRivenCard(weaponName: weapon.name, weaponSlug: weapon.slug, rivenName: title,
                                   stats: Array(orderedStats.prefix(4)), masteryRank: mr, rerolls: rolls)
        return RivenScanResult(primary: card, rerollCandidate: nil)
    }

    static func parseStatLine(_ text: String, attributes: [RivenAttrRef]) -> ParsedRivenStat? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 5 else { return nil }

        // Match "+142.5% Critical Chance", "-32.1% Zoom", or "x1.15 Damage to Grineer".
        var sign = 1.0
        var idx = t.startIndex
        if t[idx] == "+" {
            idx = t.index(after: idx)
        } else if t[idx] == "-" || t[idx] == "−" {
            sign = -1.0
            idx = t.index(after: idx)
        } else if (t[idx] == "x" || t[idx] == "X"), t.count > 2 {
            idx = t.index(after: idx)
            var numStr = ""
            var cur = idx
            while cur < t.endIndex && (t[cur].isNumber || t[cur] == ".") {
                numStr.append(t[cur])
                cur = t.index(after: cur)
            }
            if let mult = Double(numStr), mult > 0, mult < 5 {
                let pctVal = (mult - 1.0) * 100.0
                let label = String(t[cur...]).trimmingCharacters(in: .whitespaces)
                guard label.count >= 4 else { return nil }
                let attr = matchAttribute(label, attributes: attributes)
                let isNeg = attr?.positiveIsNegative == true ? pctVal > 0 : pctVal < 0
                return ParsedRivenStat(value: pctVal, rawText: t, attributeSlug: attr?.slug, isNegative: isNeg)
            }
            return nil
        } else {
            return nil
        }

        var numStr = ""
        while idx < t.endIndex && (t[idx].isNumber || t[idx] == ".") {
            numStr.append(t[idx])
            idx = t.index(after: idx)
        }
        guard let rawVal = Double(numStr), rawVal > 0, rawVal < 1000 else { return nil }
        if idx < t.endIndex && t[idx] == "%" { idx = t.index(after: idx) }
        let label = String(t[idx...]).trimmingCharacters(in: .whitespaces)
        guard label.count >= 3 else { return nil }

        let signedVal = sign * rawVal
        let attr = matchAttribute(label, attributes: attributes)
        let isNeg = attr?.positiveIsNegative == true ? signedVal > 0 : signedVal < 0
        return ParsedRivenStat(value: signedVal, rawText: t, attributeSlug: attr?.slug, isNegative: isNeg)
    }

    static func matchAttribute(_ label: String, attributes: [RivenAttrRef]) -> RivenAttrRef? {
        let target = Matcher.norm(label)
        guard target.count >= 3 else { return nil }
        var best: (RivenAttrRef, Double)?
        for a in attributes {
            let an = Matcher.norm(a.name)
            let maxLen = max(target.count, an.count)
            guard maxLen > 0 else { continue }
            let s = 1.0 - Double(Matcher.lev(target, an)) / Double(maxLen)
            if s >= 0.65, best == nil || s > best!.1 {
                best = (a, s)
            }
        }
        return best?.0
    }

    private static func parseMastery(lines: [OCRLine]) -> Int? {
        for l in lines {
            let up = l.text.uppercased()
            if up.contains("MR") || up.contains("MASTERY") {
                let digits = up.filter { $0.isASCII && $0.isNumber }
                if let n = Int(digits), (8...18).contains(n) { return n }
            }
        }
        return nil
    }

    private static func parseRerolls(lines: [OCRLine]) -> Int? {
        for l in lines {
            let t = l.text.trimmingCharacters(in: .whitespaces)
            if t.contains("↻") {
                let digits = t.filter { $0.isASCII && $0.isNumber }
                if let n = Int(digits), n >= 0, n <= 9999 { return n }
            }
        }
        return nil
    }

    private static func parseRivenTitle(lines: [OCRLine], weaponName: String) -> String? {
        let wUp = weaponName.uppercased()
        for l in lines where l.text.uppercased().contains(wUp) {
            let cleaned = l.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.count > weaponName.count + 2 { return cleaned }
        }
        return nil
    }
}
