import AppKit

/// Now-playing info and transport commands for whichever app is playing.
final class Media: ObservableObject {
    static let shared = Media()

    struct Track: Equatable {
        var title = "", artist = "", album = "", bundle = ""
        var duration = 0.0, elapsed = 0.0, timestamp = 0.0, rate = 0.0
        var playing = false
        func position(at date: Date = .now) -> Double {
            let moved = playing && timestamp > 0 ? max(0, date.timeIntervalSince1970 - timestamp) * (rate == 0 ? 1 : rate) : 0
            return min(max(0, elapsed + moved), duration > 0 ? duration : .greatestFiniteMagnitude)
        }
    }

    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var failed = false

    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var restarts = 0

    func start() {
        guard let lib = Bundle.main.path(forResource: "NowPlaying", ofType: "dylib"),
              let script = Bundle.main.path(forResource: "nowplaying", ofType: "pl") else { failed = true; return }
        let p = Process(), out = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [script, lib]
        p.standardOutput = out
        p.standardInput = inp
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.receive(data) }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.process === p else { return }
                self.track = nil; self.artwork = nil; self.buffer.removeAll()
                self.restarts += 1
                guard self.restarts < 5 else { self.failed = true; return }
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(self.restarts) * 2) { self.start() }
            }
        }
        buffer.removeAll()
        do { try p.run(); process = p; input = inp.fileHandleForWriting; failed = false } catch { failed = true }
    }

    func retry() { restarts = 0; start() }
    func stop() { let p = process; process = nil; p?.terminate() }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<nl])
            buffer = Data(buffer[buffer.index(after: nl)...])
            guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            func s(_ k: String) -> String { o[k] as? String ?? "" }
            func n(_ k: String) -> Double { (o[k] as? NSNumber)?.doubleValue ?? 0 }
            let t = Track(title: s("title"), artist: s("artist"), album: s("album"), bundle: s("bundle"),
                          duration: n("duration"), elapsed: n("elapsed"), timestamp: n("timestamp"),
                          rate: n("rate"), playing: n("playing") != 0)
            let before = track
            track = t.title.isEmpty ? nil : t
            if t.playing, !t.title.isEmpty, let before, before.title != t.title { Activities.shared.show(.track(title: t.title, artist: t.artist), for: 3) }
            if let art = (o["art"] as? String).flatMap({ Data(base64Encoded: $0) }) { artwork = NSImage(data: art) }
            else if s("artID").isEmpty { artwork = nil }
            restarts = 0
        }
    }

    private func send(_ line: String) { try? input?.write(contentsOf: Data((line + "\n").utf8)) }

    func toggle() {
        send("cmd 2")
        // Reflect the press at once; the next update confirms it.
        if var t = track { t.elapsed = t.position(); t.timestamp = Date.now.timeIntervalSince1970; t.playing.toggle(); track = t }
    }
    func next() { send("cmd 4") }
    func previous() { send("cmd 5") }
    func seek(to seconds: Double) {
        send("seek \(seconds)")
        if var t = track { t.elapsed = seconds; t.timestamp = Date.now.timeIntervalSince1970; track = t }
    }

    var playerURL: URL? { track.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundle) } }
    var playerName: String? { playerURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } }
    func openPlayer() { if let u = playerURL { NSWorkspace.shared.openApplication(at: u, configuration: .init()) } }
}

#if DEV
extension Media { func sample(_ t: Track?, _ a: NSImage?, failed f: Bool = false) { track = t; artwork = a; failed = f } }
#endif
