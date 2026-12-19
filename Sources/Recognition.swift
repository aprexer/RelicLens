import Foundation
import CoreGraphics
import Vision

/// A line of text read off the screen. `rect` is normalised (0–1) with a TOP-LEFT origin,
/// relative to the whole captured image (the Warframe window).
struct OCRLine: Sendable {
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
    /// Reads text with Apple's on-device Vision framework. Only the middle band of the
    /// screen is read, which is where the fissure reward names sit.
    static func recognize(_ source: CGImage, customWords: [String], fullScreen: Bool = false,
                          fast: Bool = false, maxWidth: Int? = nil) throws -> [OCRLine] {
        var image = source
        if let mw = maxWidth, source.width > mw, let small = downscale(source, width: mw) {
            image = small
        }
        let top: CGFloat = fullScreen ? 0 : 0.12
        let bottom: CGFloat = fullScreen ? 1 : 0.80
        let W = image.width
        let H = image.height
        let cropRect = CGRect(x: 0, y: Int(CGFloat(H) * top), width: W, height: Int(CGFloat(H) * (bottom - top)))
        let crop = fullScreen ? image : (image.cropping(to: cropRect) ?? image)
        let usedTop: CGFloat = crop === image ? 0 : top
        let usedSpan: CGFloat = crop === image ? 1 : (bottom - top)

        let req = VNRecognizeTextRequest()
        req.recognitionLevel = fast ? .fast : .accurate
        req.usesLanguageCorrection = !fast
        req.recognitionLanguages = ["en-US"]
        req.minimumTextHeight = fast ? 0.006 : 0.008
        if !fast { req.customWords = customWords }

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
    /// Upper-cases, strips punctuation and fixes common OCR digit/letter swaps.
    static func norm(_ s: String) -> [UInt8] {
        var out: [UInt8] = []
        var lastSpace = true
        for u in s.uppercased().utf8 {
            var c = u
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
            if abs(n.count - e.norm.count) > maxLen / 4 { continue }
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
    /// column against every known relic reward name.
    static func match(lines: [OCRLine], index: [IndexEntry], items: [String: RewardItem]) -> [RewardMatch] {
        let usable = lines.filter { $0.text.count >= 3 }
        var clusters: [[OCRLine]] = []
        for l in usable.sorted(by: { $0.rect.midX < $1.rect.midX }) {
            if let i = clusters.lastIndex(where: { c in
                let mean = c.reduce(CGFloat(0)) { $0 + $1.rect.midX } / CGFloat(c.count)
                return abs(mean - l.rect.midX) < 0.04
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
struct RelicHit: Sendable {
    let relicID: String
    let refinement: Refinement?
    let rect: CGRect
}

/// Finds relic names such as "AXI A1 RELIC [RADIANT]" in text read from the screen.
enum RelicMatcher {
    static let eras: [String: String] = ["LITH": "Lith", "MESO": "Meso", "NEO": "Neo", "AXI": "Axi", "REQUIEM": "Requiem"]
    static let eraWords = ["Lith", "Meso", "Neo", "Axi", "Requiem", "Relic", "Intact", "Exceptional", "Flawless", "Radiant"]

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
        guard rest.allSatisfy({ $0.isNumber }) else { return nil }
        return "\(letter)\(rest)"
    }

    static func refinement(in toks: [String]) -> Refinement? {
        Refinement.allCases.first { r in toks.contains(r.rawValue.uppercased()) }
    }

    static func match(lines: [OCRLine], relicIDs: Set<String>) -> [RelicHit] {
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
                // Refinement can be on the same line or on a line just above/below it.
                var ref = refinement(in: toks)
                if ref == nil {
                    for n in lines where abs(n.rect.midX - l.rect.midX) < 0.06 && abs(n.rect.minY - l.rect.minY) < 0.05 {
                        if let r = refinement(in: tokens(n.text)) { ref = r; break }
                    }
                }
                let dup = hits.contains { $0.relicID == id && abs($0.rect.midX - l.rect.midX) < 0.03 && abs($0.rect.midY - l.rect.midY) < 0.03 }
                if !dup { hits.append(RelicHit(relicID: id, refinement: ref, rect: l.rect)) }
            }
        }
        return hits
    }
}
