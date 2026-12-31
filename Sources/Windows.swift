import AppKit
import ApplicationServices
import SwiftUI

/// Reads and moves other apps' windows. Needs the Accessibility permission.
/// Frames are in Cocoa coordinates, origin at the bottom left of the first screen.
enum Win {
    static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height) }

    private static func get<T>(_ e: AXUIElement, _ a: String, _ t: T.Type) -> T? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v as? T : nil
    }
    private static func element(_ e: AXUIElement, _ a: String) -> AXUIElement? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    private static func app(_ pid: pid_t) -> AXUIElement { let a = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(a, 0.4); return a }

    static func focused() -> AXUIElement? { NSWorkspace.shared.frontmostApplication.flatMap { element(app($0.processIdentifier), kAXFocusedWindowAttribute) } }
    /// Ordinary windows, front to back.
    static func all(_ pid: pid_t) -> [AXUIElement] {
        (get(app(pid), kAXWindowsAttribute, [AXUIElement].self) ?? []).filter { get($0, kAXSubroleAttribute, String.self) == kAXStandardWindowSubrole && get($0, kAXMinimizedAttribute, Bool.self) != true }
    }
    static func frame(_ w: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?, o = CGPoint.zero, z = CGSize.zero
        guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &p) == .success, AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &s) == .success,
              let p, let s, AXValueGetValue(p as! AXValue, .cgPoint, &o), AXValueGetValue(s as! AXValue, .cgSize, &z) else { return nil }
        return flip(CGRect(origin: o, size: z))
    }
    /// Moving between screens can be cut short, so the result is checked and asked for again.
    static func set(_ w: AXUIElement, _ target: CGRect, tries: Int = 3) {
        put(w, target)
        guard tries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard let now = frame(w), abs(now.width - target.width) > 2 || abs(now.height - target.height) > 2 || abs(now.minX - target.minX) > 2 || abs(now.maxY - target.maxY) > 2 else { return }
            set(w, target, tries: tries - 1)
        }
    }
    private static func put(_ w: AXUIElement, _ frame: CGRect) {
        let r = flip(frame)
        var o = r.origin, z = r.size
        guard let p = AXValueCreate(.cgPoint, &o), let s = AXValueCreate(.cgSize, &z) else { return }
        // Size first so it fits, then move, then size again: the target screen may allow more.
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, s)
        AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, p)
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, s)
    }
    static func screen(of r: CGRect) -> NSScreen? {
        func area(_ s: NSScreen) -> CGFloat { let i = s.frame.intersection(r); return i.isNull ? 0 : i.width * i.height }
        return NSScreen.screens.max { area($0) < area($1) }
    }
}

enum Place: String, CaseIterable {
    case full, left, right, third1, third2, third3, twoLeft, twoRight, centre
    static let main: [Place] = [.full, .left, .right, .third1, .third2, .third3]
    var title: String {
        switch self {
        case .full: L("Tam")
        case .left: L("Sol yarı")
        case .right: L("Sağ yarı")
        case .third1: L("Sol ⅓")
        case .third2: L("Orta ⅓")
        case .third3: L("Sağ ⅓")
        case .twoLeft: L("Sol ⅔")
        case .twoRight: L("Sağ ⅔")
        case .centre: L("Orta")
        }
    }
    private var unit: CGRect {
        let t = 1.0 / 3
        switch self {
        case .full: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .left: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .right: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .third1: return CGRect(x: 0, y: 0, width: t, height: 1)
        case .third2: return CGRect(x: t, y: 0, width: t, height: 1)
        case .third3: return CGRect(x: 2 * t, y: 0, width: t, height: 1)
        case .twoLeft: return CGRect(x: 0, y: 0, width: 2 * t, height: 1)
        case .twoRight: return CGRect(x: t, y: 0, width: 2 * t, height: 1)
        case .centre: return CGRect(x: 0.15, y: 0.08, width: 0.7, height: 0.84)
        }
    }
    func rect(in v: CGRect) -> CGRect {
        let u = unit
        let x0 = (v.minX + v.width * u.minX).rounded(), x1 = (v.minX + v.width * u.maxX).rounded(), y0 = (v.minY + v.height * u.minY).rounded(), y1 = (v.minY + v.height * u.maxY).rounded()
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
    /// ⌃⌥← again and again: half, a third, two thirds.
    static func next(_ now: CGRect, in v: CGRect, left: Bool) -> Place {
        let cycle: [Place] = left ? [.left, .third1, .twoLeft] : [.right, .third3, .twoRight]
        guard let i = cycle.firstIndex(where: { let r = $0.rect(in: v); return abs(r.minX - now.minX) < 12 && abs(r.width - now.width) < 12 }) else { return cycle[0] }
        return cycle[(i + 1) % 3]
    }
}

/// Drag a window to the notch and drop it on a layout. ⌃⌥ with the arrows does the same.
final class Snapper: ObservableObject {
    static let shared = Snapper()
    struct Spot: Equatable { let screen: Int, place: Place }
    @Published private(set) var target: Spot?
    @Published private(set) var shown = false
    private(set) var active = false
    private var monitor: Any?
    private var first: (window: AXUIElement, frame: CGRect, pointer: CGPoint)?
    private var decided = false
    private var palette: NotchPanel?, ghost: NotchPanel?
    private(set) var spots: [(Spot, CGRect)] = [] // on screen

    /// Another window manager with the same shortcuts.
    static var rivalRunning: Bool { ["com.knollsoft.Rectangle", "com.knollsoft.Hookshot", "com.crowdcafe.windowmagnet"].contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } }

    /// Starts or stops with the setting and the permission.
    func update() {
        let want = Settings.shared.windowSnap && Access.trusted() && !LaunchGuard.shared.safe
        guard want != active else { return }
        active = want
        if want {
            // Called only while the mouse button is down and moving; far from a notch it returns at once.
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] e in
                if e.type == .leftMouseUp { self?.released() } else { self?.dragged(Pointer.location()) }
            }
        } else { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; reset() }
        Notches.shared.updateShortcut()
    }

    /// The window follows the pointer exactly when it is being dragged by its title bar.
    static func follows(_ a: CGRect, _ b: CGRect, from p: CGPoint, to q: CGPoint) -> Bool {
        let w = CGPoint(x: b.minX - a.minX, y: b.maxY - a.maxY), d = CGPoint(x: q.x - p.x, y: q.y - p.y)
        return abs(a.width - b.width) < 2 && hypot(w.x, w.y) >= 3 && abs(w.x - d.x) < 14 && (abs(w.y - d.y) < 14 || abs(w.y) < abs(d.y))
    }

    func dragged(_ p: CGPoint) {
        guard let i = NSScreen.screens.firstIndex(where: { NSMouseInRect(p, $0.frame, false) }) else { return }
        let f = NSScreen.screens[i].frame
        if shown {
            if p.y < f.maxY - 240 || abs(p.x - f.midX) > 420 { hide(); return }
            let t = spots.first { $0.1.insetBy(dx: -4, dy: -8).contains(p) }?.0
            if t != target { target = t; preview(); if t != nil { Haptic.tap() } }
            return
        }
        guard !decided, p.y > f.maxY - 150, abs(p.x - f.midX) < 260 else { return }
        guard let s = first else {
            if let w = Win.focused(), let r = Win.frame(w) { first = (w, r, p) } else { decided = true }
            return
        }
        guard hypot(p.x - s.pointer.x, p.y - s.pointer.y) > 8, let now = Win.frame(s.window) else { return }
        if Self.follows(s.frame, now, from: s.pointer, to: p) { show(on: i) }
        else if hypot(p.x - s.pointer.x, p.y - s.pointer.y) > 60 { decided = true } // selecting text, dragging a file…
    }
    func released() {
        if shown, let t = target, let w = first?.window, NSScreen.screens.indices.contains(t.screen) {
            let r = t.place.rect(in: NSScreen.screens[t.screen].visibleFrame)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { Win.set(w, r) } // after the app has let go
        }
        reset()
    }
    private func reset() { first = nil; decided = false; hide() }

    // MARK: Palette

    static let tile = CGSize(width: 66, height: 42)
    /// Layouts for this screen, then the three most useful for each other one.
    static func layout(on i: Int, count: Int, midX: CGFloat, top: CGFloat) -> [(Spot, CGRect)] {
        var groups = [Place.main.map { Spot(screen: i, place: $0) }]
        for j in 0..<count where j != i && groups.count < 3 { groups.append([.full, .left, .right].map { Spot(screen: j, place: $0) }) }
        let gap: CGFloat = 8, between: CGFloat = 26
        let width = groups.reduce(0) { $0 + CGFloat($1.count) * (tile.width + gap) - gap } + CGFloat(groups.count - 1) * between
        var x = midX - width / 2, out: [(Spot, CGRect)] = []
        for g in groups { for s in g { out.append((s, CGRect(x: x, y: top - tile.height, width: tile.width, height: tile.height))); x += tile.width + gap }; x += between - gap }
        return out
    }
    private func show(on i: Int) {
        let s = NSScreen.screens[i], bar = max(s.safeAreaInsets.top, 24)
        Notches.shared.closeAll()
        Notches.shared.windows.forEach { $0.holdClosed() }
        spots = Self.layout(on: i, count: NSScreen.screens.count, midX: s.frame.midX, top: s.frame.maxY - bar - 14)
        let left = spots.map(\.1.minX).min()! - 20, right = spots.map(\.1.maxX).max()! + 20, h = bar + 14 + Self.tile.height + 32
        let frame = CGRect(x: left, y: s.frame.maxY - h, width: right - left, height: h)
        let p = NotchPanel(frame: frame.insetBy(dx: -12, dy: 0), level: 6)
        p.ignoresMouseEvents = true; p.keyAllowed = false
        let v = NSHostingView(rootView: SnapPalette(origin: CGPoint(x: frame.minX - 12, y: s.frame.maxY)))
        v.safeAreaRegions = []; v.sizingOptions = []
        p.contentView = v
        p.setFrame(frame.insetBy(dx: -12, dy: 0), display: true)
        p.orderFrontRegardless()
        palette = p
        shown = true
    }
    private func hide() {
        target = nil; preview()
        guard shown else { return }
        shown = false
        let p = palette; palette = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { p?.orderOut(nil); p?.close() }
    }
    private func preview() {
        guard let t = target, NSScreen.screens.indices.contains(t.screen) else { ghost?.orderOut(nil); return }
        let r = t.place.rect(in: NSScreen.screens[t.screen].visibleFrame).insetBy(dx: 5, dy: 5)
        let g = ghost ?? {
            let g = NotchPanel(frame: r, level: -10)
            g.level = .floating; g.ignoresMouseEvents = true; g.keyAllowed = false
            let v = NSHostingView(rootView: RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.accentColor.opacity(0.22)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 2)))
            v.sizingOptions = []; g.contentView = v
            ghost = g
            return g
        }()
        if g.isVisible, !Motion.reduced { NSAnimationContext.runAnimationGroup { $0.duration = 0.16; g.animator().setFrame(r, display: true) } } else { g.setFrame(r, display: true); g.orderFrontRegardless() }
    }

    // MARK: Shortcuts

    func key(_ id: UInt32) {
        guard let w = Win.focused(), let now = Win.frame(w), let s = Win.screen(of: now) else { return }
        let v = s.visibleFrame
        switch id {
        case 10: Win.set(w, Place.next(now, in: v, left: true).rect(in: v))
        case 11: Win.set(w, Place.next(now, in: v, left: false).rect(in: v))
        case 12: Win.set(w, Place.full.rect(in: v))
        case 13: Win.set(w, Place.centre.rect(in: v))
        case 14, 15:
            let all = NSScreen.screens.sorted { $0.frame.minX < $1.frame.minX }
            guard all.count > 1, let i = all.firstIndex(of: s) else { return }
            Win.set(w, Space.real(Space.unit(now, in: v), in: all[(i + (id == 14 ? all.count - 1 : 1)) % all.count].visibleFrame))
        default: break
        }
    }
    #if DEV
    func sample(_ on: Int?, _ t: Spot?) -> NSWindow? { if let on { show(on: on); target = t; return palette } else { hide(); return nil } }
    #endif
}

private struct SnapPalette: View {
    /// Names the groups that belong to another screen.
    private var others: [(name: String, x: CGFloat, width: CGFloat, top: CGFloat)] {
        guard let here = snap.spots.first?.0.screen else { return [] }
        return Set(snap.spots.map(\.0.screen)).subtracting([here]).sorted().compactMap { i in
            let r = snap.spots.filter { $0.0.screen == i }.map(\.1)
            guard NSScreen.screens.indices.contains(i), let a = r.first, let z = r.last else { return nil }
            return (CGDisplayIsBuiltin(NSScreen.screens[i].deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0) != 0 ? L("Bu Mac") : NSScreen.screens[i].localizedName, a.minX, z.maxX - a.minX, a.maxY)
        }
    }
    let origin: CGPoint
    @ObservedObject private var snap = Snapper.shared
    @State private var out = false
    var body: some View {
        ZStack(alignment: .topLeading) {
            NotchShape(top: 10, bottom: 26).fill(.black).padding(.horizontal, 12)
            ForEach(others, id: \.name) { o in
                Text(o.name).font(.callout.weight(.semibold)).foregroundStyle(Theme.secondary).lineLimit(1).frame(width: o.width).offset(x: o.x - origin.x, y: origin.y - o.top - 22)
                Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 58).offset(x: o.x - 13 - origin.x, y: origin.y - o.top)
            }
            ForEach(Array(snap.spots.enumerated()), id: \.offset) { _, s in
                VStack(spacing: 5) {
                    Tile(place: s.0.place, on: snap.target == s.0)
                    Text(s.0.place.title).font(.callout.weight(.medium)).foregroundStyle(snap.target == s.0 ? .white : Theme.secondary)
                }
                .frame(width: s.1.width).offset(x: s.1.minX - origin.x, y: origin.y - s.1.maxY)
            }
        }
        .scaleEffect(out || Motion.reduced ? 1 : 0.8, anchor: .top).opacity(out ? 1 : 0)
        .animation(snap.shown ? Motion.open : Motion.close, value: out)
        .animation(Motion.quick, value: snap.target)
        .onAppear { out = true }.onChange(of: snap.shown) { out = snap.shown }
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
    }
    private struct Tile: View {
        let place: Place, on: Bool
        var body: some View {
            let r = place.rect(in: CGRect(x: 0, y: 0, width: 58, height: 34))
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? Color.accentColor.opacity(0.35) : Theme.card).frame(width: Snapper.tile.width, height: Snapper.tile.height)
                .overlay(alignment: .topLeading) { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? Color.accentColor : .white.opacity(0.75)).frame(width: r.width - 2, height: r.height - 2).offset(x: r.minX + 5, y: r.minY + 5) }
        }
    }
}

// MARK: Workspaces

/// A saved arrangement: which apps, where their windows go, and which pages.
struct Space: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var path: String
        var windows: [Spot] = []
        var id: String { path }
    }
    struct Spot: Codable, Equatable { var screen: String, x: Double, y: Double, w: Double, h: Double }
    var apps: [Item] = []
    var tabs: [String] = []
    var hideOthers = false

    /// Places are kept as shares of the screen, so they survive another resolution.
    static func unit(_ r: CGRect, in v: CGRect) -> CGRect { CGRect(x: (r.minX - v.minX) / v.width, y: (r.minY - v.minY) / v.height, width: r.width / v.width, height: r.height / v.height) }
    static func real(_ u: CGRect, in v: CGRect) -> CGRect {
        let w = min(1, u.width) * v.width, h = min(1, u.height) * v.height
        return CGRect(x: min(max(v.minX, v.minX + u.minX * v.width), v.maxX - w).rounded(), y: min(max(v.minY, v.minY + u.minY * v.height), v.maxY - h).rounded(), width: w.rounded(), height: h.rounded())
    }

    /// What is on screen now.
    static func capture() -> [Item] {
        let trusted = Access.trusted()
        return NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden && $0.processIdentifier != getpid() }.compactMap { a in
            guard let path = a.bundleURL?.path else { return nil }
            guard trusted else { return Item(path: path) }
            let spots = Win.all(a.processIdentifier).compactMap { w -> Spot? in
                guard let f = Win.frame(w), let s = Win.screen(of: f) else { return nil }
                let u = unit(f, in: s.visibleFrame)
                return Spot(screen: s.localizedName, x: u.minX, y: u.minY, w: u.width, h: u.height)
            }
            return spots.isEmpty ? nil : Item(path: path, windows: spots)
        }
    }

    func open() {
        for a in apps {
            let c = NSWorkspace.OpenConfiguration()
            c.activates = false
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: a.path), configuration: c) { r, _ in
                DispatchQueue.main.async { if let r { r.unhide(); if !a.windows.isEmpty, Access.trusted() { Self.arrange(r, a.windows, tries: 24) } } }
            }
        }
        if !tabs.isEmpty { openTabs() }
        if hideOthers {
            let keep = Set(apps.map(\.path) + (tabs.isEmpty ? [] : [Chrome.url?.path].compactMap { $0 }))
            for r in NSWorkspace.shared.runningApplications where r.activationPolicy == .regular && !keep.contains(r.bundleURL?.path ?? "") && r.processIdentifier != getpid() { r.hide() }
        }
        if let f = apps.first { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == f.path }?.activate() } }
    }
    /// Apps need a moment before their windows exist.
    private static func arrange(_ app: NSRunningApplication, _ spots: [Spot], tries: Int) {
        let w = Win.all(app.processIdentifier)
        if w.count < spots.count, tries > 0, !(w.count > 0 && tries < 16) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { arrange(app, spots, tries: tries - 1) }; return }
        for (w, s) in zip(w, spots) {
            guard let screen = NSScreen.screens.first(where: { $0.localizedName == s.screen }) ?? NSScreen.main else { continue }
            Win.set(w, real(CGRect(x: s.x, y: s.y, width: s.w, height: s.h), in: screen.visibleFrame))
        }
    }
    /// Pages already open stay as they are; only the missing ones are added.
    private func openTabs() {
        Chrome.tabs { r in
            var open = Set<String>()
            if case .success(let t) = r { open = Set(t.map(\.url)) }
            let missing = tabs.filter { !open.contains($0) }.compactMap(URL.init(string:))
            guard !missing.isEmpty else { return }
            let c = NSWorkspace.OpenConfiguration(); c.activates = false
            if let chrome = Chrome.url { NSWorkspace.shared.open(missing, withApplicationAt: chrome, configuration: c) } else { missing.forEach { NSWorkspace.shared.open($0) } }
        }
    }
}

extension Pin { static func space(_ s: Space, name: String, id: String = UUID().uuidString) -> Pin { var p = Pin(kind: .space, target: id, name: name); p.space = s; return p } }

struct SpacePane: View {
    let id: String? // pin being updated
    @ObservedObject var model: NotchModel
    @State private var items: [Space.Item] = []
    @State private var tabs: [Chrome.Tab] = []
    @State private var off: Set<String> = []     // apps left out
    @State private var pages: Set<String> = []   // tabs taken in
    @State private var hideOthers = false
    @ObservedObject private var permission = Permission.shared
    #if DEV
    private var trusted: Bool { Self.sample != nil || permission.granted }
    #else
    private var trusted: Bool { permission.granted }
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PaneHeader(title: id == nil ? L("Şu Anki Düzeni Kaydet") : L("Çalışma Alanını Güncelle"), model: model) {
                Toggle(L("Açarken diğerlerini gizle"), isOn: $hideOthers).toggleStyle(.switch).controlSize(.mini).font(.callout)
                Button(L("Kaydet")) { save() }.buttonStyle(PillButton(prominent: true)).keyboardShortcut(.defaultAction)
                    .disabled(model.draftName.trimmingCharacters(in: .whitespaces).isEmpty || (items.allSatisfy { off.contains($0.id) } && pages.isEmpty))
            }
            HStack(spacing: 10) {
                Field(label: L("Ad, örneğin Tasarım"), text: $model.draftName).frame(width: 240)
                if !trusted {
                    Text(L("Pencere yerleri için izin gerekiyor.")).font(.callout).foregroundStyle(Theme.warn).lineLimit(1)
                    Button(permission.waiting ? L("Bekleniyor") : L("İzin Ver")) { permission.request(open: true) }.buttonStyle(PillButton())
                }
            }
            HStack(alignment: .top, spacing: 10) {
                column(L("Uygulamalar")) {
                    ForEach(items) { a in
                        Check(on: !off.contains(a.id), title: Dock.fileName(a.path), detail: a.windows.count > 1 ? L("\(a.windows.count) pencere") : "", icon: NSWorkspace.shared.icon(forFile: a.path)) { if off.remove(a.id) == nil { off.insert(a.id) } }
                    }
                }
                column(L("Chrome sekmeleri")) {
                    if tabs.isEmpty { Text(L("Açık sekme görünmüyor")).font(.callout).foregroundStyle(Theme.secondary).padding(8) }
                    ForEach(tabs) { t in Check(on: pages.contains(t.url), title: t.title.isEmpty ? t.url : t.title, detail: "", icon: nil) { if pages.remove(t.url) == nil { pages.insert(t.url) } } }
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: permission.granted) { items = Space.capture() }
    }
    private func column<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        let body = c()
        return Module(padding: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.callout.weight(.semibold)).padding(.leading, 8)
                ScrollView { VStack(alignment: .leading, spacing: 0) { body }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 14) }.modifier(FadingScroll())
            }
        }
    }
    private func load() {
        #if DEV
        if let s = Self.sample { items = s; tabs = (try? Chrome.sample?.get()) ?? []; model.draftName = "Tasarım"; pages = Set(tabs.prefix(2).map(\.url)); return }
        #endif
        items = Space.capture()
        if let p = Settings.shared.pins.first(where: { $0.target == id }), let s = p.space {
            model.draftName = p.name; hideOthers = s.hideOthers; pages = Set(s.tabs); off = Set(items.map(\.id)).subtracting(s.apps.map(\.id))
        }
        if Chrome.running { Chrome.tabs { if case .success(let t) = $0 { tabs = t } } }
    }
    private func save() {
        let s = Space(apps: items.filter { !off.contains($0.id) }, tabs: tabs.map(\.url).filter(pages.contains), hideOthers: hideOthers), st = Settings.shared
        let name = model.draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = st.pins.firstIndex(where: { $0.target == id }) { st.pins[i].space = s; st.pins[i].name = name } else { st.add([.space(s, name: name)]) }
        model.adding = nil
    }
    #if DEV
    static var sample: [Space.Item]?
    #endif

    private struct Check: View {
        let on: Bool, title: String, detail: String, icon: NSImage?
        let flip: () -> Void
        @State private var hover = false
        var body: some View {
            Button(action: flip) {
                HStack(spacing: 8) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 14)).foregroundStyle(on ? Color.accentColor : Theme.secondary)
                    if let icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                    Text(title).font(.callout).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(detail).font(.callout).foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 8).frame(height: 27).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.card : .clear)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}
