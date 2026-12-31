import AppKit
import SwiftUI

/// Small taps under the finger on a Force Touch trackpad. One place, so the setting covers them all.
enum Haptic {
    /// Something arrived in its place: a tab, a slot, a switch.
    static func tap() { play(.alignment) }
    /// Something reached an end or changed state: a slider at its limit, an icon about to be removed.
    static func step() { play(.levelChange) }
    private static func play(_ p: NSHapticFeedbackManager.FeedbackPattern) {
        guard Settings.shared.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(p, performanceTime: .now)
    }
}

/// The one permission several features share. Asked for only when one of them is used.
enum Access {
    static var trusted: () -> Bool = { AXIsProcessTrusted() }
    static func ask(_ what: String) {
        Permission.shared.request()
        Activities.shared.show(.message(icon: "hand.raised.fill", text: L("\(what) için Erişilebilirlik izni ver")), for: 5)
    }
    static func openSettings() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
}

/// Follows the Accessibility permission while the app runs.
///
/// macOS ties the permission to one exact build of an app that has no Apple signature. After an
/// update the old switch still looks on in System Settings, but it belongs to the old build. So
/// asking always removes the old entry first; the new switch then belongs to this build.
final class Permission: ObservableObject {
    static let shared = Permission()
    @Published private(set) var granted = Access.trusted()
    @Published private(set) var waiting = false // asked, not answered yet
    /// It worked before this version, and does not any more.
    @Published private(set) var lost = false
    private var timer: Timer?
    private let d = UserDefaults.standard

    func start() {
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            // The list is written a moment after the notice.
            for s in [0.3, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + s) { self?.check() } }
        }
        granted = Access.trusted()
        if granted { d.set(true, forKey: "hadAccess") } else { lost = d.bool(forKey: "hadAccess") }
    }
    func check() {
        let now = Access.trusted()
        guard now != granted else { return }
        granted = now
        if now {
            d.set(true, forKey: "hadAccess")
            let asked = waiting
            lost = false; stop()
            if asked, !Settings.shared.toured { Notches.shared.openHere() } // back to the tour
            else if asked { Activities.shared.show(.message(icon: "checkmark.circle.fill", text: L("İzin tamam, hepsi hazır")), for: 2.5) }
        }
        Snapper.shared.update()
    }
    /// `open` also shows the page in System Settings, for buttons that say so.
    func request(open: Bool = false) {
        check()
        guard !granted else { return }
        // Already asked: removing the entry again could undo the switch the user is on.
        guard !waiting else { if open { Access.openSettings() }; return }
        waiting = true
        timer?.invalidate()
        var left = 300
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in left -= 1; self?.check(); if left == 0 { self?.stop() } }
        DispatchQueue.global(qos: .userInitiated).async {
            Self.forget()
            DispatchQueue.main.async {
                AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
                if open { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Access.openSettings() } }
            }
        }
    }
    private func stop() { timer?.invalidate(); timer = nil; waiting = false }

    /// Removes this app's own entry from the Accessibility list, and nothing else.
    static func forget() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "Accessibility", id]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        if (try? p.run()) != nil { p.waitUntilExit() }
    }
    #if DEV
    func sample(granted g: Bool, waiting w: Bool = false, lost l: Bool = false) { granted = g; waiting = w; lost = l }
    #endif
}

/// Keys sent to the front app. The held shortcut keys must not leak into them.
enum Keys {
    static func command(_ code: CGKeyCode) {
        let src = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }
    /// Seconds since the user last typed anywhere. Replaced in tests.
    static var idle: () -> Double = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) }
}

/// The slider under the pointer, so two fingers can move it without pressing.
final class ScrollTarget {
    static weak var current: ScrollTarget?
    var value = 0.0
    var change: (Double) -> Void = { _ in }
    func scroll(_ d: Double) { value = min(1, max(0, value + d)); change(value) }
}

/// Scrolling on the notch: volume, or with ⌥ the brightness of that screen.
enum NotchScroll {
    private static var last = Date.distantPast
    /// Fingers up means more, whichever scroll direction the user prefers.
    static func amount(_ dy: Double, precise: Bool, inverted: Bool) -> Double { (inverted ? -dy : dy) / (precise ? 380 : 24) }
    static func amount(_ e: NSEvent) -> Double {
        e.momentumPhase == [] ? amount(e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas, inverted: e.isDirectionInvertedFromDevice) : 0
    }
    static func handle(_ e: NSEvent, screen: CGDirectDisplayID?) {
        let d = amount(e)
        guard d != 0 else { return }
        apply(d, brightness: e.modifierFlags.contains(.option), screen: screen)
    }
    static func apply(_ d: Double, brightness: Bool, screen: CGDirectDisplayID?) {
        let s = SystemControls.shared, fresh = Date.now.timeIntervalSince(last) > 1
        last = .now
        if brightness {
            guard let id = screen, let v = Displays.shared.nudge(id, d) else { return }
            Activities.shared.show(.level(icon: "sun.max.fill", value: v), for: 1.2)
        } else {
            if fresh { s.refresh() }
            guard s.canSetVolume else { Activities.shared.show(.message(icon: "speaker.slash", text: L("Bu çıkışın sesi kendi düğmesinden ayarlanır")), for: 2); return }
            let v = min(1, max(0, Double(s.muted ? 0 : s.volume) + d))
            s.setVolume(Float(v))
            Activities.shared.show(.level(icon: v == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", value: v), for: 1.2)
        }
    }
}

/// A second black card under the panel: a large preview, or a list to pick from.
final class Flyout {
    static let shared = Flyout()
    private var window: NotchPanel?
    private(set) var id: String?
    private var anchor: CGRect?          // for lists: the place that keeps it open
    private var outside: Date?
    var frame: CGRect? { id == nil ? nil : window?.frame }
    var view: NSView? { id == nil ? nil : window?.contentView }

    func show<V: View>(_ id: String, size: CGSize, under panel: CGRect, x: CGFloat? = nil, anchor: CGRect? = nil, _ view: V) {
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: panel.midX, y: panel.midY)) }?.frame ?? panel
        let left = min(max((x ?? panel.midX) - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8)
        let f = CGRect(x: left, y: panel.minY - 8 - size.height, width: size.width, height: size.height)
        let w = window ?? { let w = NotchPanel(frame: f, level: 4); w.hasShadow = true; w.keyAllowed = false; window = w; return w }()
        let fresh = self.id == nil
        self.id = id; self.anchor = anchor; outside = nil
        w.ignoresMouseEvents = anchor == nil
        let h = NotchHost(rootView: view.frame(width: size.width, height: size.height).background(Color.black).foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)).environment(\.colorScheme, .dark))
        h.safeAreaRegions = []; h.sizingOptions = []
        w.contentView = h
        w.setFrame(f, display: true)
        w.invalidateShadow()
        if fresh { w.alphaValue = 0; w.orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; w.animator().alphaValue = 1 }
    }
    func hide(_ only: String? = nil) {
        guard let w = window, id != nil, only == nil || only == id else { return }
        id = nil; anchor = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.12; w.animator().alphaValue = 0 }) { [weak self] in
            if self?.id == nil { w.orderOut(nil); w.contentView = nil }
        }
    }
    /// Lists stay while the pointer is on them or on the icon they came from.
    func holds(_ p: CGPoint) -> Bool { anchor != nil && (frame?.insetBy(dx: -10, dy: -10).contains(p) ?? false) }
    func tick(_ p: CGPoint) {
        guard id != nil, let anchor else { return }
        if holds(p) || anchor.contains(p) { outside = nil; return }
        if let t = outside { if Date.now.timeIntervalSince(t) > 0.25 { hide() } } else { outside = .now }
    }
}

/// What a clip looks like up close.
struct ClipPreview: View {
    let clip: Clip, image: NSImage?
    var body: some View {
        if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).padding(10)
        } else {
            let t = clip.text.trimmingCharacters(in: .whitespacesAndNewlines)
            VStack(alignment: .leading, spacing: 8) {
                Text(t.prefix(4000)).font(.body).lineSpacing(2).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
                Text(L("\(t.count.formatted()) karakter, \(t.split(whereSeparator: \.isNewline).count.formatted()) satır")).font(.callout).foregroundStyle(Theme.secondary)
            }
            .padding(18)
        }
    }
    static func worth(_ c: Clip) -> Bool { Clipboard.shared.imageURL(c) != nil || [.text, .link].contains(c.kind) && (c.text.count > 90 || c.text.filter(\.isNewline).count > 2) }

    static func show(_ c: Clip, model: NotchModel) {
        let panel = model.openFrame()
        let room = CGSize(width: 560, height: min(420, max(160, panel.minY - (NSScreen.screens.first { $0.frame.intersects(panel) }?.frame.minY ?? 0) - 40)))
        guard let u = Clipboard.shared.imageURL(c) else {
            let lines = c.text.split(whereSeparator: \.isNewline).reduce(0) { $0 + 1 + $1.count / 74 }
            Flyout.shared.show(c.id.uuidString, size: CGSize(width: room.width, height: min(room.height, CGFloat(lines) * 19 + 76)), under: panel, ClipPreview(clip: c, image: nil))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let src = CGImageSourceCreateWithURL(u as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                       kCGImageSourceThumbnailMaxPixelSize: 1200] as CFDictionary) else { return }
            DispatchQueue.main.async {
                guard hovered == c.id, model.open else { return }
                let k = min((room.width - 20) / CGFloat(cg.width), (room.height - 20) / CGFloat(cg.height), 1)
                Flyout.shared.show(c.id.uuidString, size: CGSize(width: max(120, CGFloat(cg.width) * k + 20), height: max(80, CGFloat(cg.height) * k + 20)), under: panel, ClipPreview(clip: c, image: NSImage(cgImage: cg, size: .zero)))
            }
        }
    }
    /// The card under the pointer. The preview waits a moment, then follows quickly from card to card.
    static private(set) var hovered: UUID?
    static func hover(_ c: Clip, _ on: Bool, model: NotchModel) {
        if !on { if hovered == c.id { hovered = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { if hovered == nil { Flyout.shared.hide(c.id.uuidString) } } }; return }
        hovered = c.id
        guard Settings.shared.previews else { return }
        guard worth(c) else { Flyout.shared.hide(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (Flyout.shared.id == nil ? 0.5 : 0.12)) { if hovered == c.id, model.open, Pointer.buttons() == 0 { show(c, model: model) } }
    }
}

/// Open Chrome tabs, shown under the Chrome icon of the strip.
struct ChromeTabsList: View {
    let tabs: [Chrome.Tab]?
    let model: NotchModel
    static let row: CGFloat = 30
    static func size(_ n: Int?) -> CGSize { CGSize(width: 360, height: n.map { CGFloat(min(max($0, 1), 9)) * row + 20 } ?? 52) }

    var body: some View {
        if let tabs {
            if tabs.isEmpty { Text(L("Açık web sayfası yok")).font(.callout).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { ScrollView { VStack(spacing: 0) { ForEach(tabs) { t in Row(tab: t) { Chrome.go(t); model.dismiss() } } }.padding(10) }.scrollIndicators(.never) }
        } else {
            Button(L("Açık Sekmeleri Göster")) { Self.load(model: model) }.buttonStyle(PillButton()).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private struct Row: View {
        let tab: Chrome.Tab
        let go: () -> Void
        @State private var hover = false
        var body: some View {
            Button(action: go) {
                HStack(spacing: 8) {
                    if let p = Pin.tab(tab.url, title: tab.title) { PinIcon(pin: p, size: 20) }
                    Text(tab.title.isEmpty ? tab.url : tab.title).font(.callout).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8).frame(height: ChromeTabsList.row).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hover ? Theme.cardHover : .clear)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }.help(tab.title)
        }
    }

    private static var place: (x: CGFloat, anchor: CGRect) = (0, .zero)
    /// Never makes macOS ask by itself: without permission it offers a button.
    static func hover(x: CGFloat, model: NotchModel) {
        guard Settings.shared.previews, Chrome.running else { return }
        let panel = model.openFrame()
        place = (panel.minX + x, CGRect(x: panel.minX + x - 30, y: panel.minY - 12, width: 60, height: Metrics.dock + 20))
        Chrome.permission { p in
            guard model.open, place.anchor.contains(Pointer.location()) else { return }
            if p == .granted { load(model: model) } else if p == .unknown { present(nil, model) }
        }
    }
    #if DEV
    static func sample(_ m: NotchModel) { let f = m.openFrame(); place = (f.minX + 200, CGRect(x: f.minX + 170, y: f.minY - 12, width: 60, height: 90)); present((try? Chrome.sample?.get()) ?? [], m) }
    #endif
    private static func load(model: NotchModel) { Chrome.tabs { r in if case .success(let t) = r, model.open { present(t, model) } else { Flyout.shared.hide() } } }
    private static func present(_ t: [Chrome.Tab]?, _ model: NotchModel) {
        Flyout.shared.show("chrome", size: size(t?.count), under: model.openFrame(), x: place.x, anchor: place.anchor, ChromeTabsList(tabs: t, model: model))
    }
}
