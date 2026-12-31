import AppKit
import CryptoKit

/// Finds new versions on the project's GitHub page and installs them when the user says so.
/// Nothing is sent but the request itself.
final class Updates: ObservableObject {
    static let shared = Updates()
    static let page = URL(string: "https://github.com/kscarfi/uyy-centugum/releases/latest")!
    private static let feed = URL(string: "https://api.github.com/repos/kscarfi/uyy-centugum/releases/latest")!

    struct Release: Equatable { let version: String, notes: String, dmg: URL, sha256: String, size: Int }
    enum State: Equatable { case idle, checking, current, available(Release), downloading(Release, Double), installing(Release), failed(String) }
    @Published private(set) var state = State.idle
    private var timer: Timer?
    private var watch: NSKeyValueObservation?

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    var ready: Release? { if case .available(let r) = state { r } else { nil } }
    var busy: Bool { switch state { case .checking, .downloading, .installing: true; default: false } }

    // MARK: Reading

    static func newer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    /// nil when the page has no installer with a checksum: such a file is never installed.
    static func parse(_ data: Data) -> Release? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], o["draft"] as? Bool != true, o["prerelease"] as? Bool != true,
              let tag = o["tag_name"] as? String,
              let a = (o["assets"] as? [[String: Any]])?.first(where: { ($0["name"] as? String)?.hasSuffix(".dmg") == true }),
              let u = (a["browser_download_url"] as? String).flatMap(URL.init(string:)), u.scheme == "https", u.host() == "github.com",
              let digest = a["digest"] as? String, digest.hasPrefix("sha256:") else { return nil }
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, notes: o["body"] as? String ?? "", dmg: u, sha256: String(digest.dropFirst(7)).lowercased(), size: a["size"] as? Int ?? 0)
    }

    // MARK: Checking

    func start() {
        let d = UserDefaults.standard, before = d.string(forKey: "lastVersion")
        d.set(Self.version, forKey: "lastVersion")
        if let before, before != Self.version, Self.newer(Self.version, than: before) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Activities.shared.show(.message(icon: "checkmark.seal.fill", text: L("\(Self.version) sürümüne güncellendi")), for: 4) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.auto() }
        timer?.tolerance = 1800
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.auto() }
    }
    private func auto() {
        guard Settings.shared.autoUpdate, !busy else { return }
        if let r = ready { ask(r) } else { check(quiet: true) }
    }
    /// A bad moment, such as a meeting, is tried again a little later.
    private func ask(_ r: Release) {
        guard ready == r else { return }
        if !UpdateAsk.shared.offer(r) { DispatchQueue.main.asyncAfter(deadline: .now() + 600) { [weak self] in self?.ask(r) } }
    }
    func check(quiet: Bool = false) {
        guard !busy else { return }
        let old = state
        if !quiet { state = .checking }
        var q = URLRequest(url: Self.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: q) { data, r, _ in
            let code = (r as? HTTPURLResponse)?.statusCode, found = code == 200 ? data.flatMap(Self.parse) : nil
            DispatchQueue.main.async { [self] in
                guard let found else { state = quiet ? old : .failed(L("Yeni sürüm bilgisi alınamadı. İnternetini kontrol edip tekrar dene.")); return }
                guard Self.newer(found.version, than: Self.version) else { state = quiet ? .idle : .current; return }
                state = .available(found)
                if quiet { ask(found) }
            }
        }.resume()
    }

    // MARK: Installing

    func install() {
        guard case .available(let r) = state else { return }
        state = .downloading(r, 0)
        let t = URLSession.shared.downloadTask(with: r.dmg) { [self] file, resp, _ in
            var kept: URL?
            if let file, (resp as? HTTPURLResponse)?.statusCode == 200 {
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("centik-\(UUID().uuidString).dmg")
                if (try? FileManager.default.moveItem(at: file, to: u)) != nil { kept = u }
            }
            DispatchQueue.main.async { [self] in
                watch = nil
                guard let kept else { state = .failed(L("İndirme tamamlanamadı. Tekrar dene.")); return }
                state = .installing(r)
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Self.replace(Bundle.main.bundleURL, from: kept, expecting: r.version, sha256: r.sha256, keepIn: Self.old)
                    DispatchQueue.main.async { self.finish(result, kept) }
                }
            }
        }
        watch = t.progress.observe(\.fractionCompleted) { [weak self] p, _ in
            DispatchQueue.main.async { if case .downloading(let r, let old)? = self?.state, p.fractionCompleted - old > 0.02 { self?.state = .downloading(r, p.fractionCompleted) } }
        }
        t.resume()
    }
    private func finish(_ problem: Problem?, _ dmg: URL) {
        switch problem {
        case nil:
            try? FileManager.default.removeItem(at: dmg)
            Self.relaunch()
        case .damaged:
            try? FileManager.default.removeItem(at: dmg)
            state = .failed(L("İndirilen dosya doğrulanamadı, kurulmadı. Tekrar dene."))
        case .blocked:
            // macOS did not let the app change itself. The installer window does the same by hand.
            NSWorkspace.shared.open(dmg)
            state = .failed(L("Kendiliğinden kurulamadı. Açılan pencerede uygulamayı Uygulamalar'a sürükle, sonra Çentuğum'u yeniden aç."))
        }
    }

    enum Problem: Error { case damaged, blocked }
    @discardableResult private static func tool(_ path: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
    /// Checks the download, then swaps the app in one step, so a failure leaves the old one whole.
    static func replace(_ app: URL, from dmg: URL, expecting version: String, sha256: String, keepIn: URL? = nil) -> Problem? {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: dmg, options: .mappedIfSafe), SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sha256 else { return .damaged }
        let mount = fm.temporaryDirectory.appendingPathComponent("centik-surum-\(UUID().uuidString)")
        guard tool("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path]) else { return .damaged }
        defer { tool("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }
        guard let new = (try? fm.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil))?.first(where: { $0.pathExtension == "app" }),
              let b = Bundle(url: new), b.bundleIdentifier == Bundle(url: app)?.bundleIdentifier,
              b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version,
              tool("/usr/bin/codesign", ["--verify", "--deep", "--strict", new.path]) else { return .damaged }
        do {
            let room = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
            defer { try? fm.removeItem(at: room) }
            let copy = room.appendingPathComponent(app.lastPathComponent)
            guard tool("/usr/bin/ditto", ["--noqtn", new.path, copy.path]) else { return .blocked }
            if let keepIn { keep(app, in: keepIn) }
            _ = try fm.replaceItemAt(app, withItemAt: copy)
            return nil
        } catch { return .blocked }
    }

    // MARK: Going back

    static let old = AppPaths.support.appendingPathComponent("Onceki")
    /// The version before this one, kept under a name that is not an app, so macOS never opens it by itself.
    static func previous(in dir: URL = old) -> (folder: URL, version: String)? {
        guard let f = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?.first(where: { $0.pathExtension == "onceki" }),
              let info = NSDictionary(contentsOf: f.appendingPathComponent("Contents/Info.plist")), let v = info["CFBundleShortVersionString"] as? String else { return nil }
        return (f, v)
    }
    private static func keep(_ app: URL, in dir: URL) {
        let fm = FileManager.default
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if !tool("/usr/bin/ditto", [app.path, dir.appendingPathComponent("uygulama.onceki").path]) { try? fm.removeItem(at: dir) }
    }
    /// Puts the kept version in the place of the app. The kept copy stays until the next update.
    static func restore(_ app: URL, from dir: URL = old) -> Problem? {
        let fm = FileManager.default
        guard let p = previous(in: dir) else { return .damaged }
        do {
            let room = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
            defer { try? fm.removeItem(at: room) }
            let copy = room.appendingPathComponent(app.lastPathComponent)
            guard tool("/usr/bin/ditto", [p.folder.path, copy.path]), tool("/usr/bin/codesign", ["--verify", "--deep", "--strict", copy.path]),
                  Bundle(url: copy)?.bundleIdentifier == Bundle(url: app)?.bundleIdentifier else { return .damaged }
            _ = try fm.replaceItemAt(app, withItemAt: copy)
            return nil
        } catch { return .blocked }
    }
    func goBack() {
        guard !busy else { return }
        switch Self.restore(Bundle.main.bundleURL) {
        case nil:
            // Do not offer the version the user just left. A newer one is offered as usual.
            UserDefaults.standard.set(Self.version, forKey: "skipVersion")
            LaunchGuard.shared.settled()
            Self.relaunch()
        case .damaged: state = .failed(L("Önceki sürüm bozulmuş, geri dönülemedi."))
        case .blocked: state = .failed(L("macOS uygulamayı değiştirmeye izin vermedi."))
        }
    }
    /// Starts the app again once this copy has gone.
    static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; open \"$2\"", "sh", String(getpid()), Bundle.main.bundleURL.path]
        try? p.run()
        NSApp.terminate(nil)
    }
    #if DEV
    func sample(_ s: State) { state = s }
    #endif
}
