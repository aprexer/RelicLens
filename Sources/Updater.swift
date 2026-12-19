import Foundation
import AppKit

// Keeps RelicLens up to date from its GitHub Releases.
//
// Checking: asks GitHub for the latest published release of Aprexer/RelicLens (drafts and
// pre-releases are ignored) and compares its tag with this app's version.
//
// Installing (only when the user clicks Update):
//  - Downloaded app (no source folder next to it): downloads RelicLens.zip from the release,
//    checks its bundle ID, version and code signature, swaps it in place of the running app
//    and relaunches it.
// A copy built from source gets new source plus a rebuild:
//  - git checkout (the README's install): fast-forwards `main` to the release tag. Refuses if
//    the folder has local changes, is on another branch, or points at another repository.
//  - ZIP download (no .git): downloads the release's source archive from GitHub and replaces
//    the source files. Build output, debug files and settings are left alone.
// Then it runs build.command, which replaces RelicLens.app and restarts it. If the build
// fails, the current app stays in place.

/// A published GitHub Release of RelicLens.
struct ReleaseInfo: Equatable, Sendable {
    let tag: String        // e.g. "v1.2"
    let version: String    // e.g. "1.2"
    let title: String
    let notes: String
    let page: URL
    /// The ready-to-run app attached to the release (RelicLens.zip), if there is one.
    let appDownload: URL?
}

struct UpdateError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Version numbers like "1.2", "1.2.3" or "v1.2".
enum Version {
    static func parts(_ s: String) -> [Int]? {
        var t = Substring(s)
        if t.hasPrefix("v") { t = t.dropFirst() }
        let comps = t.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(comps.count) else { return nil }
        var out: [Int] = []
        for c in comps {
            guard !c.isEmpty, c.count <= 6, c.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(c) else { return nil }
            out.append(n)
        }
        return out
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        guard let x = parts(a), let y = parts(b) else { return false }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0
            let q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}

enum UpdateClient {
    static func request(_ url: URL, version: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("RelicLens/\(version)", forHTTPHeaderField: "User-Agent")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 30
        return req
    }

    /// The latest published release, or nil if the repository has none yet.
    static func latestRelease(repo: String, currentVersion: String) async throws -> ReleaseInfo? {
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        let (data, resp) = try await URLSession.shared.data(for: request(url, version: currentVersion))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        if code == 403 || code == 429 { throw UpdateError("GitHub is limiting requests right now. Try again in an hour.") }
        guard code == 200 else { throw UpdateError("GitHub answered with error \(code).") }
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tag = o["tag_name"] as? String, Version.parts(tag) != nil else {
            throw UpdateError("GitHub's release information wasn't in the expected format.")
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        var page = URL(string: "https://github.com/\(repo)/releases/tag/\(tag)")!
        if let s = o["html_url"] as? String, s.lowercased().hasPrefix("https://github.com/\(repo.lowercased())/"),
           let u = URL(string: s) {
            page = u
        }
        let name = (o["name"] as? String).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        var download: URL?
        for a in (o["assets"] as? [[String: Any]]) ?? [] where a["name"] as? String == "RelicLens.zip" {
            if let s = a["browser_download_url"] as? String,
               s.lowercased().hasPrefix("https://github.com/\(repo.lowercased())/releases/download/"),
               let u = URL(string: s) {
                download = u
            }
        }
        return ReleaseInfo(tag: tag, version: version, title: name ?? "RelicLens \(tag)",
                           notes: (o["body"] as? String) ?? "", page: page, appDownload: download)
    }
}

enum InstallMethod: Equatable {
    case git        // source folder that is a git checkout
    case download   // source folder from a ZIP of the source
    case app        // a downloaded, ready-to-run app
}

enum UpdateInstaller {
    /// Things in the install folder that an update never replaces.
    static let keep: Set<String> = [".git", "RelicLens.app", "build", "debug", "build.log", ".build.lock", ".DS_Store"]
    static let bundleID = "com.ben.reliclens"

    /// True when the app sits in the folder it was built in (build.command and Sources/ next to it).
    static func isSourceFolder(_ dir: URL) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: dir.appendingPathComponent("build.command").path)
            && fm.fileExists(atPath: dir.appendingPathComponent("Sources").path, isDirectory: &isDir) && isDir.boolValue
    }

    /// How the app at `appURL` can be updated, or an error explaining why it can't update itself.
    static func method(for dir: URL, repo: String, appURL: URL? = nil) async throws -> InstallMethod {
        let fm = FileManager.default
        guard isSourceFolder(dir) else {
            if let appURL, appURL.path.contains("/AppTranslocation/") {
                throw UpdateError("macOS is running RelicLens from a temporary copy. Drag RelicLens into your Applications folder, open it from there, then update.")
            }
            guard fm.isWritableFile(atPath: dir.path) else {
                throw UpdateError("RelicLens can't write to \(dir.path). Move it to your Applications folder, or download the new version from GitHub.")
            }
            return .app
        }
        let tools = await run("/usr/bin/xcrun", ["--find", "swiftc"])
        guard tools.status == 0 else {
            throw UpdateError("Updating needs Apple's command line tools. Run xcode-select --install in Terminal, then try again.")
        }
        guard fm.fileExists(atPath: dir.appendingPathComponent(".git").path) else { return .download }

        let remote = await git(dir, ["remote", "get-url", "origin"])
        var r = remote.output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if r.hasSuffix("/") { r.removeLast() }
        if r.hasSuffix(".git") { r.removeLast(4) }
        let slug = repo.lowercased()
        guard remote.status == 0, r.hasSuffix("github.com/\(slug)") || r.hasSuffix("github.com:\(slug)") else {
            throw UpdateError("This folder is a git checkout of a different repository, so RelicLens won't update it. Update it with git yourself.")
        }
        let branch = await git(dir, ["symbolic-ref", "--short", "HEAD"])
        let b = branch.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard branch.status == 0, b == "main" else {
            throw UpdateError("This folder is on the git branch \"\(b)\", not main, so RelicLens won't update it. Switch to main or update it with git yourself.")
        }
        let status = await git(dir, ["status", "--porcelain", "--untracked-files=no"])
        guard status.status == 0, status.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw UpdateError("This folder has changes that aren't committed, so RelicLens won't overwrite them. Commit or stash them, or update it with git yourself.")
        }
        return .git
    }

    /// Fast-forwards the checkout's main branch to the release tag.
    static func gitUpdate(_ dir: URL, tag: String, expectedVersion: String) async throws {
        guard Version.parts(tag) != nil else { throw UpdateError("The release tag \"\(tag)\" isn't a version number.") }
        let fetch = await git(dir, ["fetch", "--quiet", "--tags", "--force", "origin"])
        guard fetch.status == 0 else {
            throw UpdateError("git couldn't download the update: \(lastLine(fetch.output))")
        }
        let ref = "refs/tags/\(tag)"
        let plist = await git(dir, ["show", "\(ref):Info.plist"])
        guard plist.status == 0 else { throw UpdateError("The release \(tag) wasn't found on GitHub.") }
        try checkInfoPlist(Data(plist.output.utf8), expectedVersion: expectedVersion, tag: tag)
        let merge = await git(dir, ["merge", "--ff-only", "--quiet", "\(ref)^{commit}"])
        guard merge.status == 0 else {
            throw UpdateError("git couldn't move this folder to \(tag), probably because main has commits that aren't on GitHub. Update it with git yourself.")
        }
    }

    /// Downloads the release's source archive and puts its files in place of the old ones.
    static func downloadUpdate(_ dir: URL, tag: String, expectedVersion: String, repo: String,
                               workDir: URL, appVersion: String) async throws {
        guard Version.parts(tag) != nil else { throw UpdateError("The release tag \"\(tag)\" isn't a version number.") }
        let fm = FileManager.default
        let work = workDir.appendingPathComponent("update-\(tag)")
        try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let url = URL(string: "https://api.github.com/repos/\(repo)/tarball/\(tag)")!
        let (tmp, resp) = try await URLSession.shared.download(for: UpdateClient.request(url, version: appVersion))
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw UpdateError("GitHub didn't send the update (error \((resp as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        let archive = work.appendingPathComponent("source.tar.gz")
        try fm.moveItem(at: tmp, to: archive)
        let out = work.appendingPathComponent("source")
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
        let untar = await run("/usr/bin/tar", ["-xzf", archive.path, "-C", out.path])
        guard untar.status == 0 else { throw UpdateError("The update archive couldn't be opened: \(lastLine(untar.output))") }

        let tops = try fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        var isDir: ObjCBool = false
        guard tops.count == 1, let root = tops.first,
              fm.fileExists(atPath: root.appendingPathComponent("build.command").path),
              fm.fileExists(atPath: root.appendingPathComponent("Sources").path, isDirectory: &isDir), isDir.boolValue else {
            throw UpdateError("The update archive doesn't look like RelicLens source code.")
        }
        try checkInfoPlist(Data(contentsOf: root.appendingPathComponent("Info.plist")), expectedVersion: expectedVersion, tag: tag)

        for item in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            let name = item.lastPathComponent
            if keep.contains(name) { continue }
            let dest = dir.appendingPathComponent(name)
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.copyItem(at: item, to: dest)
        }
    }

    /// Downloads RelicLens.zip, checks it, and puts it in place of the app at `appURL`.
    static func appUpdate(appURL: URL, download: URL, tag: String, expectedVersion: String,
                          workDir: URL, appVersion: String) async throws {
        let fm = FileManager.default
        let work = workDir.appendingPathComponent("update-\(tag)")
        try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        var req = URLRequest(url: download)
        req.setValue("RelicLens/\(appVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 120
        let (tmp, resp) = try await URLSession.shared.download(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw UpdateError("GitHub didn't send the update (error \((resp as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        let zip = work.appendingPathComponent("RelicLens.zip")
        try fm.moveItem(at: tmp, to: zip)
        let out = work.appendingPathComponent("unzipped")
        let unzip = await run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
        guard unzip.status == 0 else { throw UpdateError("The update couldn't be unzipped: \(lastLine(unzip.output))") }

        let newApp = out.appendingPathComponent("RelicLens.app")
        guard fm.fileExists(atPath: newApp.appendingPathComponent("Contents/MacOS/RelicLens").path) else {
            throw UpdateError("The download doesn't contain RelicLens.app.")
        }
        try checkInfoPlist(Data(contentsOf: newApp.appendingPathComponent("Contents/Info.plist")),
                           expectedVersion: expectedVersion, tag: tag)
        let verify = await run("/usr/bin/codesign", ["--verify", "--strict", newApp.path])
        guard verify.status == 0 else {
            throw UpdateError("The downloaded app's signature is broken, so it wasn't installed.")
        }
        // If this copy is signed by a developer team, the update must be signed by the same team.
        if let team = await teamID(appURL), await teamID(newApp) != team {
            throw UpdateError("The downloaded app is signed by a different developer, so it wasn't installed.")
        }

        // Stage next to the current app (same volume), then swap.
        let staged = appURL.deletingLastPathComponent().appendingPathComponent(".RelicLens-update.app")
        try? fm.removeItem(at: staged)
        try fm.moveItem(at: newApp, to: staged)
        do {
            _ = try fm.replaceItemAt(appURL, withItemAt: staged)
        } catch {
            try? fm.removeItem(at: staged)
            throw UpdateError("The new version couldn't replace the old one: \(error.localizedDescription)")
        }
    }

    /// The Team ID an app is signed with, or nil for ad-hoc/unsigned apps.
    static func teamID(_ app: URL) async -> String? {
        let r = await run("/usr/bin/codesign", ["-dv", app.path])
        for line in r.output.split(separator: "\n") where line.hasPrefix("TeamIdentifier=") {
            let v = String(line.dropFirst("TeamIdentifier=".count))
            return v == "not set" ? nil : v
        }
        return nil
    }

    /// Waits for this process to quit, then opens the app again.
    static func relaunch(_ appURL: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.3; done; /usr/bin/open \"$2\"",
                       "sh", String(ProcessInfo.processInfo.processIdentifier), appURL.path]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    /// Makes sure the release really is the version its tag says, so a mislabelled release
    /// can't cause an endless "update available" loop.
    static func checkInfoPlist(_ data: Data, expectedVersion: String, tag: String) throws {
        guard let d = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              d["CFBundleIdentifier"] as? String == bundleID else {
            throw UpdateError("The release \(tag) doesn't contain a valid RelicLens Info.plist.")
        }
        let v = d["CFBundleShortVersionString"] as? String ?? "?"
        guard v == expectedVersion else {
            throw UpdateError("The release \(tag) is labelled as version \(v), not \(expectedVersion), so it wasn't installed. Please report this on GitHub.")
        }
    }

    /// Runs build.command, which replaces RelicLens.app and restarts it (ending this process).
    /// Only returns if the build stops before that, with its exit status.
    static func build(_ dir: URL) async -> Int32 {
        await withCheckedContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [dir.appendingPathComponent("build.command").path]
            p.currentDirectoryURL = dir
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            p.terminationHandler = { cont.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { cont.resume(returning: -1) }
        }
    }

    static func git(_ dir: URL, _ args: [String]) async -> (status: Int32, output: String) {
        await run("/usr/bin/git", ["-C", dir.path] + args, env: ["GIT_TERMINAL_PROMPT": "0"])
    }

    static func run(_ exe: String, _ args: [String], env: [String: String] = [:]) async -> (status: Int32, output: String) {
        await Task.detached(priority: .utility) { () -> (status: Int32, output: String) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            if !env.isEmpty {
                p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
            }
            let pipe = Pipe()
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = pipe
            p.standardError = pipe
            do { try p.run() } catch { return (-1, error.localizedDescription) }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
    }

    static func lastLine(_ s: String) -> String {
        s.split(separator: "\n").last.map(String.init) ?? "unknown error"
    }
}

@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    static let repo = "Aprexer/RelicLens"

    enum Phase: Equatable {
        case idle, checking, upToDate, noReleases, available
        case working(String)
        case failed(String)
    }

    @Published var autoCheck: Bool {
        didSet {
            UserDefaults.standard.set(autoCheck, forKey: "autoCheckUpdates")
            schedule()
        }
    }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var latest: ReleaseInfo?
    @Published private(set) var lastChecked: Date?

    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private var timer: Timer?

    init() {
        UserDefaults.standard.register(defaults: ["autoCheckUpdates": true])
        _autoCheck = Published(initialValue: UserDefaults.standard.bool(forKey: "autoCheckUpdates"))
    }

    var installFolder: URL { Bundle.main.bundleURL.deletingLastPathComponent() }

    /// The newer release, if there is one.
    var available: ReleaseInfo? {
        guard let l = latest, Version.isNewer(l.version, than: currentVersion) else { return nil }
        return l
    }

    var isBusy: Bool {
        switch phase {
        case .checking, .working: return true
        default: return false
        }
    }

    func start() {
        schedule()
        guard autoCheck else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            await self.check()
        }
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard autoCheck else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in await Updater.shared.check() }
        }
    }

    func check() async {
        guard !isBusy else { return }
        phase = .checking
        do {
            let r = try await UpdateClient.latestRelease(repo: Self.repo, currentVersion: currentVersion)
            latest = r
            lastChecked = Date()
            phase = r == nil ? .noReleases : (available != nil ? .available : .upToDate)
        } catch {
            phase = .failed("Couldn't check for updates: \(error.localizedDescription)")
        }
    }

    func install() {
        guard let r = available, !isBusy else { return }
        phase = .working("Getting ready…")
        let dir = installFolder
        let work = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/RelicLens")
        Task { @MainActor in
            do {
                let appURL = Bundle.main.bundleURL
                let method = try await UpdateInstaller.method(for: dir, repo: Self.repo, appURL: appURL)
                phase = .working("Downloading \(r.tag) from GitHub…")
                if method == .app {
                    guard let download = r.appDownload else {
                        throw UpdateError("\(r.tag) doesn't have a ready-made app download. Get it from the release page on GitHub.")
                    }
                    try await UpdateInstaller.appUpdate(appURL: appURL, download: download, tag: r.tag,
                                                        expectedVersion: r.version, workDir: work, appVersion: currentVersion)
                    phase = .working("Restarting…")
                    UpdateInstaller.relaunch(appURL)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    NSApp.terminate(nil)
                    return
                }
                switch method {
                case .git:
                    try await UpdateInstaller.gitUpdate(dir, tag: r.tag, expectedVersion: r.version)
                case .download:
                    try await UpdateInstaller.downloadUpdate(dir, tag: r.tag, expectedVersion: r.version, repo: Self.repo,
                                                             workDir: work, appVersion: currentVersion)
                case .app:
                    break
                }
                phase = .working("Building \(r.tag). RelicLens restarts by itself when it's done, in about a minute.")
                let status = await UpdateInstaller.build(dir)
                phase = status == 0
                    ? .working("Restarting…")
                    : .failed("The new version didn't build (exit \(status)), so you're still on \(currentVersion). Details are in build.log in \(dir.path).")
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func openReleasePage() {
        let page = available?.page ?? latest?.page ?? URL(string: "https://github.com/\(Self.repo)/releases")!
        NSWorkspace.shared.open(page)
    }
}
