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
    static func recognize(_ image: CGImage, customWords: [String]) throws -> [OCRLine] {
        let top: CGFloat = 0.12
        let bottom: CGFloat = 0.80
        let W = image.width
        let H = image.height
        let cropRect = CGRect(x: 0, y: Int(CGFloat(H) * top), width: W, height: Int(CGFloat(H) * (bottom - top)))
        let crop = image.cropping(to: cropRect) ?? image
        let usedTop: CGFloat = crop === image ? 0 : top
        let usedSpan: CGFloat = crop === image ? 1 : (bottom - top)

        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.recognitionLanguages = ["en-US"]
        req.minimumTextHeight = 0.008
        req.customWords = customWords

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
