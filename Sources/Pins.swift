import AppKit
import SwiftUI

/// Something kept in the strip: an app, a browser tab or a WhatsApp chat.
struct Pin: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case app, tab, whatsapp, space }
    var kind: Kind
    var target: String // app path, web address, or phone number in international form
    var name: String
    var viaApp = false // WhatsApp only: the Mac app instead of WhatsApp Web
    var chromeID: String? // the very tab that was pinned, while Chrome keeps it
    var space: Space? // workspaces only
    var id: String { "\(kind.rawValue):\(target)" }
    var path: String? { kind == .app ? target : nil }

    static func app(_ path: String) -> Pin { Pin(kind: .app, target: path, name: Dock.fileName(path)) }

    static func tab(_ address: String, title: String?, chromeID: String? = nil) -> Pin? {
        guard let u = URL(string: address), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let host = u.host() else { return nil }
        // Unread counters such as "(12)" would be stale by tomorrow.
        let t = (title ?? "").replacing(/\s*\(\d+\+?\)\s*/, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return Pin(kind: .tab, target: address, name: t.isEmpty ? host.replacingOccurrences(of: "www.", with: "") : t, chromeID: chromeID)
    }

    static func whatsapp(name: String, phone: String, viaApp: Bool) -> Pin? {
        guard let n = normalPhone(phone) else { return nil }
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Pin(kind: .whatsapp, target: n, name: t.isEmpty ? "+\(n)" : t, viaApp: viaApp)
    }

    /// "0532 000 00 00" and "+90 532…" both become "90532…". Numbers without a country code are taken as Turkish.
    static func normalPhone(_ s: String) -> String? {
        var d = s.filter { $0.isASCII && $0.isNumber }
        if s.trimmingCharacters(in: .whitespaces).hasPrefix("+") {}
        else if d.hasPrefix("00") { d.removeFirst(2) }
        else if d.hasPrefix("0"), d.count == 11 { d = "9" + d }
        else if d.count == 10 { d = "90" + d }
        return (8...15).contains(d.count) ? d : nil
    }
}

/// Finds and opens tabs in Google Chrome. macOS asks the user once for permission.
enum Chrome {
    static let id = "com.google.Chrome"
    struct Tab: Identifiable, Equatable { let id: String, title: String, url: String }
    enum Failure: Error { case notRunning, denied, other }

    static var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
    static var running: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }

    static let listScript = """
    on run
      set out to {}
      tell application id "com.google.Chrome"
        repeat with w in windows
          set us to URL of tabs of w
          set ts to title of tabs of w
          set ids to id of tabs of w
          repeat with i from 1 to count of us
            set end of out to (item i of ts) & (character id 31) & (item i of us) & (character id 31) & ((item i of ids) as text)
          end repeat
        end repeat
      end tell
      set AppleScript's text item delimiters to character id 30
      return out as text
    end run
    """

    /// Arguments: the pinned tab's own id, its site, the address, the address without its
    /// fragment, a prefix for sites that are one app, and an address to load in the found tab.
    /// Empty arguments are skipped. The closest match wins.
    static let goScript = """
    on run argv
      set {tid, site, exact, base, pre, dest} to argv
      tell application id "com.google.Chrome"
        repeat with pass from 1 to 4
          repeat with w in windows
            set us to URL of tabs of w
            set ids to id of tabs of w
            repeat with i from 1 to count of us
              set u to item i of us
              set hit to false
              if pass is 1 and tid is not "" then set hit to (((item i of ids) as text) is tid and u starts with site)
              if pass is 2 then set hit to (u is exact)
              if pass is 3 and base is not "" then set hit to (u is base or u starts with (base & "#"))
              if pass is 4 and pre is not "" then set hit to (u starts with pre)
              if hit then
                set active tab index of w to i
                if dest is not "" then set URL of tab i of w to dest
                set index of w to 1
                activate
                return "found"
              end if
            end repeat
          end repeat
        end repeat
      end tell
      return "none"
    end run
    """

    private static func run(_ script: String, _ args: [String], _ done: @escaping (Result<String, Failure>) -> Void) {
        guard running else { done(.failure(.notRunning)); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(), out = Pipe(), err = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script] + args
            p.standardOutput = out; p.standardError = err
            guard (try? p.run()) != nil else { DispatchQueue.main.async { done(.failure(.other)) }; return }
            let o = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let e = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            DispatchQueue.main.async {
                if p.terminationStatus == 0 { done(.success(o.trimmingCharacters(in: .newlines))) }
                else { done(.failure(e.contains("-1743") ? .denied : .other)) }
            }
        }
    }

    #if DEV
    static var sample: Result<[Tab], Failure>?
    #endif
    static func tabs(_ done: @escaping (Result<[Tab], Failure>) -> Void) {
        #if DEV
        if let sample { done(sample); return }
        #endif
        run(listScript, []) { r in done(r.map(parse)) }
    }
    static func parse(_ s: String) -> [Tab] {
        s.split(separator: "\u{1e}").compactMap { row in
            let f = row.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
            return f.count == 3 && f[1].hasPrefix("http") ? Tab(id: f[2], title: f[0], url: f[1]) : nil
        }
    }

    /// How to look for a pinned tab: [id, site, address, address without fragment, app prefix, address to load].
    static func search(_ p: Pin) -> [String] {
        let c = URLComponents(string: p.target), host = c?.host ?? ""
        let site = "\(c?.scheme ?? "https")://\(host)/"
        var bare = c; bare?.fragment = nil
        // Sites where every page is the same app, so any open tab of it is the right one.
        let apps = ["mail.google.com", "calendar.google.com", "web.whatsapp.com", "app.slack.com", "music.youtube.com", "open.spotify.com", "web.telegram.org", "messages.google.com"]
        return [p.chromeID ?? "", site, p.target, bare?.string ?? p.target, apps.contains(host) ? site : "", ""]
    }

    /// Goes to the tab if it is open, otherwise opens the address.
    static func go(_ p: Pin) {
        run(goScript, search(p)) { r in
            if case .success("found") = r { return }
            open(p.target)
        }
    }
    /// Uses the WhatsApp Web tab that is already open, if any.
    static func whatsapp(_ phone: String) {
        let chat = "https://web.whatsapp.com/send?phone=\(phone)"
        run(goScript, ["", "", chat, "", "https://web.whatsapp.com/", chat]) { r in
            if case .success("found") = r { return }
            open(chat)
        }
    }
    private static func open(_ address: String) {
        guard let u = URL(string: address) else { return }
        if let c = url { NSWorkspace.shared.open([u], withApplicationAt: c, configuration: NSWorkspace.OpenConfiguration()) } else { NSWorkspace.shared.open(u) }
    }
    static func go(_ t: Tab) { go(Pin(kind: .tab, target: t.url, name: t.title, chromeID: t.id)) }
    enum Permission { case granted, unknown, denied }
    /// Asks macOS what the user has already decided, without showing anything.
    static func permission(_ done: @escaping (Permission) -> Void) {
        #if DEV
        if sample != nil { done(.granted); return }
        #endif
        guard running else { done(.denied); return }
        DispatchQueue.global(qos: .userInitiated).async {
            var d = AEAddressDesc()
            let raw = Array(id.utf8)
            AECreateDesc(typeApplicationBundleID, raw, raw.count, &d)
            let r = AEDeterminePermissionToAutomateTarget(&d, typeWildCard, typeWildCard, false)
            AEDisposeDesc(&d)
            DispatchQueue.main.async { done(r == noErr ? .granted : r == -1744 ? .unknown : .denied) }
        }
    }
    static func openPermission() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }
}

/// Icons, running state and opening of what is in the strip.
final class Dock: ObservableObject {
    static let shared = Dock()
    @Published private(set) var running: Set<String> = []
    @Published private(set) var siteIcons: [String: NSImage] = [:]
    @Published var bouncing: String?
    private var icons: [String: NSImage] = [:]
    private var asked: Set<String> = []
    private let iconDir = AppPaths.support.appendingPathComponent("Simgeler")

    func refresh() {
        let now = Set(NSWorkspace.shared.runningApplications.compactMap { $0.activationPolicy == .regular ? $0.bundleURL?.resolvingSymlinksInPath().path : nil })
        if now != running { running = now }
    }
    func isRunning(_ p: Pin) -> Bool { p.path.map { running.contains(URL(fileURLWithPath: $0).resolvingSymlinksInPath().path) } ?? false }
    func missing(_ p: Pin) -> Bool { p.path.map { !FileManager.default.fileExists(atPath: $0) } ?? false }
    static func fileName(_ path: String) -> String { FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "") }

    /// nil means there is no picture yet; the caller draws a letter tile.
    func icon(_ p: Pin) -> NSImage? {
        switch p.kind {
        case .app:
            if let i = icons[p.target] { return i }
            let i = NSWorkspace.shared.icon(forFile: p.target)
            icons[p.target] = i
            return i
        case .tab:
            guard let host = URL(string: p.target)?.host() else { return nil }
            if siteIcons[host] == nil { loadSiteIcon(host) }
            return siteIcons[host]
        case .whatsapp, .space: return nil
        }
    }

    /// Taken from the site itself, once, and kept on disk.
    private func loadSiteIcon(_ host: String) {
        guard asked.insert(host).inserted else { return }
        let file = iconDir.appendingPathComponent(host + ".img")
        if let i = NSImage(contentsOf: file) { DispatchQueue.main.async { self.siteIcons[host] = i }; return }
        Task {
            for name in ["apple-touch-icon.png", "favicon.ico"] {
                guard let u = URL(string: "https://\(host)/\(name)"), let (d, r) = try? await URLSession.shared.data(from: u),
                      (r as? HTTPURLResponse)?.statusCode == 200, d.count < 2_000_000, let i = NSImage(data: d), i.isValid, i.size.width > 0 else { continue }
                try? FileManager.default.createDirectory(at: iconDir, withIntermediateDirectories: true)
                try? d.write(to: file)
                await MainActor.run { self.siteIcons[host] = i }
                return
            }
        }
    }

    func open(_ p: Pin) {
        switch p.kind {
        case .app: launch(p.target)
        case .tab: Chrome.go(p)
        case .space: p.space?.open()
        case .whatsapp:
            if p.viaApp, let u = URL(string: "whatsapp://send?phone=\(p.target)") { NSWorkspace.shared.open(u) } else { Chrome.whatsapp(p.target) }
        }
        if !isRunning(p) {
            bouncing = p.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in if self?.bouncing == p.id { self?.bouncing = nil } }
        }
    }
    func launch(_ path: String) {
        let c = NSWorkspace.OpenConfiguration()
        c.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: c)
    }
    func open(_ files: [URL], with p: Pin) {
        guard let path = p.path else { return }
        NSWorkspace.shared.open(files, withApplicationAt: URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration())
    }
}

/// The icon that follows the pointer while something is dragged off the strip.
final class DragGhost {
    static let shared = DragGhost()
    private let size = CGSize(width: 120, height: 92)
    private lazy var window: NotchPanel = {
        let w = NotchPanel(frame: CGRect(origin: .zero, size: size), level: 5)
        w.ignoresMouseEvents = true
        w.keyAllowed = false
        let h = NSHostingView(rootView: GhostView(state: state))
        h.safeAreaRegions = []; h.sizingOptions = []
        w.contentView = h
        return w
    }()
    final class State: ObservableObject { @Published var pin: Pin?; @Published var removing = false; @Published var gone = false }
    let state = State()

    func move(_ p: Pin, removing: Bool) {
        if state.pin != p { state.pin = p; state.gone = false }
        if state.removing != removing { state.removing = removing; if removing { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) } }
        let m = Pointer.location()
        window.setFrameOrigin(CGPoint(x: m.x - size.width / 2, y: m.y - 30))
        if !window.isVisible { window.orderFrontRegardless() }
    }
    func end(poof: Bool) {
        guard poof else { hide(); return }
        state.gone = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.hide() }
    }
    private func hide() { window.orderOut(nil); state.pin = nil; state.removing = false; state.gone = false }

    private struct GhostView: View {
        @ObservedObject var state: State
        var body: some View {
            VStack(spacing: 6) {
                Text("Kaldır").font(.callout.weight(.medium)).padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Capsule().fill(Color(white: 0.2))).foregroundStyle(.white)
                    .opacity(state.removing && !state.gone ? 1 : 0).scaleEffect(state.removing ? 1 : 0.8)
                if let p = state.pin {
                    PinIcon(pin: p, size: 44).opacity(state.gone ? 0 : state.removing ? 0.8 : 0.95)
                        .scaleEffect(state.gone && !Motion.reduced ? 1.6 : 1.08).blur(radius: state.gone && !Motion.reduced ? 10 : 0)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Motion.quick, value: state.removing)
            .animation(.easeOut(duration: 0.3), value: state.gone)
        }
    }
}
