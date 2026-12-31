import AppKit
import CoreAudio
import SwiftUI

/// Which tab fits the moment. Off unless the user turns it on.
enum SmartTab {
    static func pick(meeting: Bool = Agenda.shared.next.map { $0.start.timeIntervalSinceNow < 600 } ?? false,
                     copied: Double = Clipboard.shared.age, playing: Bool = Media.shared.track?.playing == true) -> Tab? {
        meeting ? .today : copied < 60 ? .clipboard : playing ? .media : nil
    }
}

/// A countdown before a meeting, and the microphone while it goes on.
/// Sleeps on one timer until the next moment that matters.
final class Meetings: ObservableObject {
    static let shared = Meetings()
    enum Phase: Equatable {
        case soon(Agenda.Item, started: Bool)
        case call(Agenda.Item)
        var item: Agenda.Item { switch self { case .soon(let i, _), .call(let i): i } }
    }
    @Published private(set) var phase: Phase?
    private var timer: Timer?
    private var mic: AudioDeviceID = 0
    private var listener: AudioObjectPropertyListenerBlock?

    static func phase(_ items: [Agenda.Item], at now: Date, micInUse: Bool) -> Phase? {
        let real = items.filter { !$0.allDay && $0.end > now }
        if let i = real.first(where: { $0.start > now && $0.start.timeIntervalSince(now) <= 300 }) { return .soon(i, started: false) }
        let on = real.filter { $0.start <= now && $0.join != nil }
        if micInUse, let i = on.last { return .call(i) }
        return on.last { now.timeIntervalSince($0.start) < 180 }.map { .soon($0, started: true) }
    }
    /// The next time the answer above can change.
    static func boundary(_ items: [Agenda.Item], after now: Date) -> Date {
        let midnight = Calendar.current.startOfDay(for: now) + 86400 + 5
        return items.filter { !$0.allDay }.flatMap { [$0.start - 300, $0.start, $0.start + 180, $0.end] }.filter { $0 > now }.min().map { min($0, midnight) } ?? midnight
    }

    /// Called when the calendar, the clock or the microphone changes.
    func plan() {
        timer?.invalidate(); timer = nil
        guard Settings.shared.meetingAlerts, Agenda.shared.access == .granted else { listen(false); if phase != nil { phase = nil }; return }
        let items = Agenda.shared.items, now = Date.now
        listen(items.contains { !$0.allDay && $0.join != nil && $0.start <= now && $0.end > now })
        let new = Self.phase(items, at: now, micInUse: listener != nil && inUse), old = phase
        if new != old {
            phase = new
            if case .soon(let i, false)? = new, old?.item.id != i.id {
                Activities.shared.show(.message(icon: "calendar", text: L("\(i.title), \(max(1, Int((i.start.timeIntervalSinceNow / 60).rounded()))) dk sonra")), for: 5)
            }
        }
        let next = Self.boundary(items, after: now), day = Calendar.current.startOfDay(for: now)
        timer = Timer(fire: next + 0.2, interval: 0, repeats: false) { [weak self] _ in
            if Calendar.current.startOfDay(for: .now) != day { Agenda.shared.refresh() }
            self?.plan()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain) }
    private var inUse: Bool {
        var a = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere), v: UInt32 = 0, n = UInt32(4)
        return AudioObjectGetPropertyData(mic, &a, 0, nil, &n, &v) == 0 && v != 0
    }
    private func listen(_ on: Bool) {
        var running = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        if on, listener == nil {
            var a = Self.address(kAudioHardwarePropertyDefaultInputDevice), n = UInt32(4)
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &mic)
            guard mic != 0 else { return }
            let l: AudioObjectPropertyListenerBlock = { [weak self] _, _ in SystemControls.shared.refresh(); self?.plan() }
            AudioObjectAddPropertyListenerBlock(mic, &running, .main, l)
            listener = l
            SystemControls.shared.refresh()
        } else if !on, let l = listener {
            AudioObjectRemovePropertyListenerBlock(mic, &running, .main, l)
            listener = nil
        }
    }
    #if DEV
    func sample(_ p: Phase?) { phase = p }
    #endif
}

/// New screenshots land on the shelf. Spotlight tells us, so nothing is polled.
final class Shots {
    static let shared = Shots()
    private var query: NSMetadataQuery?
    private var seen = Set<String>()

    func update() {
        guard Settings.shared.catchShots else { query?.stop(); query = nil; NotificationCenter.default.removeObserver(self); return }
        guard query == nil else { return }
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemIsScreenCapture = 1 AND kMDItemFSCreationDate > %@", Date.now as NSDate)
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        q.notificationBatchingInterval = 0.5
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .NSMetadataQueryDidUpdate, object: q)
        q.start()
        query = q
    }
    @objc private func changed(_ n: Notification) {
        for i in n.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem] ?? [] {
            guard let p = i.value(forAttribute: NSMetadataItemPathKey) as? String, seen.insert(p).inserted else { continue }
            add(URL(fileURLWithPath: p))
        }
    }
    /// Our own recording is announced by itself.
    func know(_ path: String) { seen.insert(path) }
    func add(_ u: URL) {
        guard Settings.shared.visibleTabs.contains(.shelf), FileManager.default.fileExists(atPath: u.path) else { return }
        Shelf.shared.addShot(u) { Activities.shared.show(.shot($0), for: 6, tab: .shelf) }
    }
}

/// Tells when Claude Code finishes a long job or waits for approval.
/// Uses Claude Code's own hooks, added only when the user turns this on.
final class CodeAlerts: ObservableObject {
    static let shared = CodeAlerts()
    private static let mark = "claude-olay.sh"
    static var settingsFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    static var folder = AppPaths.support.appendingPathComponent("Olaylar")
    static var script: URL { folder.deletingLastPathComponent().appendingPathComponent(mark) }
    @Published private(set) var on = false
    private var source: DispatchSourceFileSystemObject?
    private var started: [String: Date] = [:]

    // MARK: Claude Code's settings file

    static func merged(_ root: [String: Any], adding: Bool) -> [String: Any]? {
        var root = root
        guard root["hooks"] == nil || root["hooks"] is [String: Any] else { return nil }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for (event, matcher) in [("UserPromptSubmit", nil), ("Stop", nil), ("Notification", "permission_prompt|elicitation_dialog")] as [(String, String?)] {
            guard hooks[event] == nil || hooks[event] is [[String: Any]] else { return nil }
            var groups = (hooks[event] as? [[String: Any]] ?? []).filter { g in !((g["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String)?.contains(mark) == true } }
            if adding {
                var g: [String: Any] = ["hooks": [["type": "command", "command": "[ -x '\(script.path)' ] && '\(script.path)' || true", "timeout": 5] as [String: Any]]]
                if let matcher { g["matcher"] = matcher }
                groups.append(g)
            }
            hooks[event] = groups.isEmpty ? nil : groups
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        return root
    }
    private static func read() -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: settingsFile.path) else { return [:] }
        return (try? Data(contentsOf: settingsFile)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    static var installed: Bool { ((read()?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]] ?? []).contains { g in (g["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.contains(mark) == true } } }

    /// Returns a message when it could not be done. The file is left alone if it cannot be read.
    func set(_ want: Bool) -> String? {
        let fm = FileManager.default
        guard let old = Self.read(), let new = Self.merged(old, adding: want) else { return L("Claude Code ayar dosyası okunamadı, bir şey değiştirilmedi.") }
        do {
            if want {
                try fm.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try Self.scriptText.write(to: Self.script, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.script.path)
            }
            let file = Self.settingsFile.resolvingSymlinksInPath()
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let mode = (try? fm.attributesOfItem(atPath: file.path)[.posixPermissions]) ?? 0o600
            if fm.fileExists(atPath: file.path) {
                let copy = file.deletingLastPathComponent().appendingPathComponent("settings.json.centik-yedek")
                try? fm.removeItem(at: copy); try fm.copyItem(at: file, to: copy)
            }
            try JSONSerialization.data(withJSONObject: new, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]).write(to: file, options: .atomic)
            try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
            if !want { try? fm.removeItem(at: Self.script) }
        } catch { return L("Claude Code ayarı değiştirilemedi: \(error.localizedDescription)") }
        update()
        return nil
    }

    /// Passes on the event name, session and folder. What was typed or answered is never stored.
    static var scriptText: String { """
    #!/bin/sh
    # Uyy Çentuğum!: Claude Code bitince ya da onay bekleyince çentikte haber verir.
    in=$(cat)
    pgrep -ax Centik >/dev/null || exit 0
    f() { printf %s "$in" | /usr/bin/plutil -extract "$1" raw -o - - 2>/dev/null; }
    e=$(f hook_event_name)
    # Still waiting for background work: not finished yet.
    [ "$e" = Stop ] && [ "$(f background_tasks)" -gt 0 ] 2>/dev/null && exit 0
    d='\(folder.path)'
    t=$(mktemp "$d/.XXXXXXXX") || exit 0
    printf '%s\\n%s\\n%s\\n' "$e" "$(f session_id)" "$(f cwd)" > "$t"
    mv "$t" "$d/$(basename "$t" | tr -d .).olay"
    exit 0

    """ }

    // MARK: Events

    /// Watches the folder only while this is on. macOS wakes us when a file appears.
    func update() {
        on = Self.installed
        guard on else { source?.cancel(); source = nil; return }
        guard source == nil else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        collect(quiet: true)
        let fd = Darwin.open(Self.folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in self?.collect(quiet: false) }
        s.setCancelHandler { Darwin.close(fd) }
        s.resume()
        source = s
    }
    private func collect(quiet: Bool) {
        let fm = FileManager.default
        for f in ((try? fm.contentsOfDirectory(atPath: Self.folder.path)) ?? []).filter({ $0.hasSuffix(".olay") }) {
            let u = Self.folder.appendingPathComponent(f), t = try? String(contentsOf: u, encoding: .utf8)
            try? fm.removeItem(at: u)
            let l = (t ?? "").components(separatedBy: "\n")
            if !quiet, l.count >= 3 { event(l[0], l[1], l[2]) }
        }
    }
    static let long: TimeInterval = 20
    static var watching: () -> Bool = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.anthropic.claudefordesktop" }
    func event(_ name: String, _ session: String, _ cwd: String, now: Date = .now) {
        switch name {
        case "UserPromptSubmit": started[session] = now
        case "Stop":
            let took = started.removeValue(forKey: session).map { now.timeIntervalSince($0) } ?? .infinity
            if took >= Self.long { say("checkmark.circle.fill", "bitti", session, cwd) }
        case "Notification": say("hand.raised.fill", L("onay bekliyor"), session, cwd)
        default: break
        }
    }
    private func say(_ icon: String, _ what: String, _ session: String, _ cwd: String) {
        guard !Self.watching() else { return } // already looking at it
        Claude.shared.loadSessions {
            let title = Claude.shared.sessions.first { $0.cli == session }?.title ?? (cwd.contains("/scratch-workspaces/") || cwd.isEmpty ? "Claude" : (cwd as NSString).lastPathComponent)
            Activities.shared.show(.message(icon: icon, text: "\(title.prefix(34))\(title.count > 34 ? "…" : "") \(what)"), for: 7, tab: .claude)
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: "\(title) \(what)", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }
}
