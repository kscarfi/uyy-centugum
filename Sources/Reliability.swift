import AppKit

/// Counts starts that did not last. After two in a row the app starts with the parts that talk
/// to the rest of the system switched off, so it can always be opened, updated or taken back.
final class LaunchGuard: ObservableObject {
    static let shared = LaunchGuard()
    @Published private(set) var safe = false
    private let file: URL
    static let settle = 15.0

    init(file: URL = AppPaths.support.appendingPathComponent("acilis.txt")) { self.file = file }

    /// Written to disk before anything else runs: a crash leaves the count behind.
    func begin() {
        let failed = (try? String(contentsOf: file, encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
        safe = failed >= 2
        try? String(failed + 1).write(to: file, atomically: true, encoding: .utf8)
    }
    /// It stayed up, or was closed on purpose.
    func settled() { try? "0".write(to: file, atomically: true, encoding: .utf8) }

    func watch() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle) { [weak self] in self?.settled() }
    }
    /// Starts once more with everything on.
    func normal() { settled(); Updates.relaunch() }
    #if DEV
    func sample(_ on: Bool) { safe = on }
    #endif
}

/// The report macOS writes when the app crashes, cut down to what helps to find the cause.
/// It is only read here, and copied only when the user asks.
final class CrashReport: ObservableObject {
    static let shared = CrashReport()
    @Published private(set) var file: URL?
    private static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")

    func look() {
        let d = UserDefaults.standard
        guard let seen = d.object(forKey: "crashSeen") as? Date else { d.set(Date.now, forKey: "crashSeen"); return }
        DispatchQueue.global(qos: .utility).async {
            let id = Bundle.main.bundleIdentifier ?? ""
            let files = ((try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("Centik") && $0.pathExtension == "ips" }
                .compactMap { u in (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate.map { (u, $0) } }
                .filter { $0.1 > seen }.sorted { $0.1 > $1.1 }
            let mine = files.first { (try? String(contentsOf: $0.0, encoding: .utf8))?.prefix(2000).contains("\"\(id)\"") == true }
            DispatchQueue.main.async {
                guard let mine else { return }
                self.file = mine.0
                Activities.shared.show(.message(icon: "exclamationmark.bubble.fill", text: L("Çentuğum beklenmedik şekilde kapanmıştı")), for: 5)
            }
        }
    }
    func copy() {
        guard let f = file, let raw = try? String(contentsOf: f, encoding: .utf8) else { file = nil; return }
        Clipboard.shared.write(Self.short(raw) ?? raw)
        Activities.shared.show(.message(icon: "checkmark.circle.fill", text: L("Rapor kopyalandı")), for: 2.5)
        dismiss()
    }
    func dismiss() { file = nil; UserDefaults.standard.set(Date.now, forKey: "crashSeen") }

    /// Two JSON objects: a line about the app, then the report.
    static func short(_ raw: String) -> String? {
        guard let cut = raw.firstIndex(of: "\n"),
              let head = try? JSONSerialization.jsonObject(with: Data(raw[..<cut].utf8)) as? [String: Any],
              let r = try? JSONSerialization.jsonObject(with: Data(raw[cut...].utf8)) as? [String: Any] else { return nil }
        func text(_ v: Any?) -> String {
            guard let v, JSONSerialization.isValidJSONObject(v), let d = try? JSONSerialization.data(withJSONObject: v, options: .sortedKeys) else { return "-" }
            return String(decoding: d, as: UTF8.self)
        }
        let images = r["usedImages"] as? [[String: Any]] ?? [], threads = r["threads"] as? [[String: Any]] ?? []
        let n = r["faultingThread"] as? Int ?? 0, thread = threads.indices.contains(n) ? threads[n] : [:]
        func line(_ f: [String: Any]) -> String {
            let i = f["imageIndex"] as? Int ?? -1, image = images.indices.contains(i) ? images[i]["name"] as? String ?? "?" : "?"
            return image + "  " + (f["symbol"] as? String ?? "+\(f["imageOffset"] as? Int ?? 0)")
        }
        let frames = (thread["frames"] as? [[String: Any]] ?? []).prefix(40).map(line), last = (r["lastExceptionBacktrace"] as? [[String: Any]] ?? []).prefix(20).map(line)
        return (["Uyy Çentuğum! \(head["app_version"] as? String ?? "?")", "\(head["os_version"] as? String ?? "?")", "\(head["timestamp"] as? String ?? "?")",
                 "exception: " + text(r["exception"]), "termination: " + text(r["termination"]), "queue: \(thread["queue"] as? String ?? "-")"]
            + (last.isEmpty ? [] : ["", "exception backtrace:"] + last) + ["", "thread \(n):"] + frames).joined(separator: "\n")
    }
    #if DEV
    func sample(_ u: URL?) { file = u }
    #endif
}

/// Asks "2.8 is ready, update now?" in the small card under the notch.
/// Once a day at most and three times in all; the panel keeps its button after that.
final class UpdateAsk: ObservableObject {
    static let shared = UpdateAsk()
    @Published private(set) var shown: Updates.Release?

    /// Whether to ask now, from how often and when this version was asked about.
    static func due(times: Int, last: Date?, now: Date) -> Bool { times < 3 && (last.map { now.timeIntervalSince($0) > 20 * 3600 } ?? true) }

    /// Returns false when now is a bad moment; it is tried again with the next check.
    @discardableResult func offer(_ r: Updates.Release, now: Date = .now) -> Bool {
        let d = UserDefaults.standard, same = d.string(forKey: "askVersion") == r.version
        if d.string(forKey: "skipVersion") == r.version { return true }
        guard Self.due(times: same ? d.integer(forKey: "askTimes") : 0, last: same ? d.object(forKey: "askDate") as? Date : nil, now: now) else { return true }
        guard Settings.shared.toured, Notches.shared.current == nil, Meetings.shared.phase == nil, !Recorder.shared.on, Notches.shared.windows.contains(where: { !$0.model.peek }) else { return false }
        d.set(r.version, forKey: "askVersion"); d.set((same ? d.integer(forKey: "askTimes") : 0) + 1, forKey: "askTimes"); d.set(now, forKey: "askDate")
        shown = r
        Notches.shared.showCard()
        return true
    }
    func done() { shown = nil }
    #if DEV
    func sample(_ r: Updates.Release?) { shown = r }
    #endif
}
