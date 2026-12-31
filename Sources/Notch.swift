import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Where the pointer is. Replaced in tests.
enum Pointer {
    static var location: () -> CGPoint = { NSEvent.mouseLocation }
    static var buttons: () -> Int = { NSEvent.pressedMouseButtons }
}

/// State of the notch on one screen.
final class NotchModel: ObservableObject {
    @Published var open = false
    @Published var hinting = false // pointer is on the notch, about to open
    @Published var pinned = false
    @Published var keyboard = false // opened with a shortcut
    @Published var receiving = false // opened by a file being dragged
    // The add screen lives here so that nothing typed is lost if the panel closes.
    @Published var adding: AddKind? { didSet { if adding == nil { draftName = ""; draftPhone = ""; draftQuery = ""; draftText = "" } } }
    @Published var draftName = ""
    @Published var draftPhone = ""
    @Published var draftQuery = ""
    @Published var draftText = ""
    @Published var peek = false // the small card: player or meeting
    var hasNotch: Bool
    var closedSize: CGSize
    var close: () -> Void = {}
    var expand: () -> Void = {}                // from the small card to the whole panel
    var openFrame: () -> CGRect = { .zero }    // on screen
    var hasKeyboard: () -> Bool = { false }
    var typing: () -> Bool = { false }
    /// Screens where leaving by accident would lose something.
    private var resting: DispatchWorkItem?
    /// Resting on a tab opens it. Passing over does not, and neither does typing or dragging.
    func rest(on t: Tab, _ on: Bool) {
        resting?.cancel(); resting = nil
        let s = Settings.shared
        guard on, s.hoverTabs else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.open, self.adding == nil, s.lastTab != t, !self.typing(), Pointer.buttons() == 0 else { return }
            s.lastTab = t
        }
        resting = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }
    /// The cards carry numbers: opened from the keyboard, and nothing typed yet.
    func numbered(_ s: Settings) -> Bool {
        keyboard && adding == nil && s.toured && s.lastTab == .clipboard && s.visibleTabs.contains(.clipboard) && Clipboard.shared.query.isEmpty && !UserDefaults.standard.bool(forKey: "clipShowsSnippets")
    }
    var holds: Bool { switch adding { case nil, .search, .note, .mirror: false; default: true } }
    /// Closes after an action, unless the user pinned the panel open.
    func dismiss(after s: Double = 0) {
        guard !pinned else { return }
        if s == 0 { close() } else { DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in if self?.pinned == false { self?.close() } } }
    }

    init(screen: NSScreen) {
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            hasNotch = true
            closedSize = CGSize(width: r.minX - l.maxX, height: screen.safeAreaInsets.top)
        } else {
            hasNotch = false
            closedSize = CGSize(width: 180, height: 6)
        }
    }
}

enum Metrics {
    static let width: CGFloat = 660
    static let margin: CGFloat = 16
    static let content: CGFloat = 216
    static let tabs: CGFloat = 32
    static let dock: CGFloat = 70
    static let shadow: CGFloat = 40
    static let peek = CGSize(width: 400, height: 76)
    static func header(_ m: NotchModel) -> CGFloat { m.hasNotch ? max(m.closedSize.height, 30) : 32 }
    static func height(_ m: NotchModel, dock showDock: Bool) -> CGFloat {
        header(m) + 6 + tabs + 12 + content + (showDock ? dock : 0) + margin
    }
}

final class NotchPanel: NSPanel {
    var keyAllowed = true
    override var canBecomeKey: Bool { keyAllowed }
    override var canBecomeMain: Bool { false }
    // Keep it over the menu bar; AppKit would push it below.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }

    convenience init(frame: CGRect, level: Int) {
        self.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + level)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        allowsToolTipsWhenApplicationIsInactive = true // we never are the active app
        becomesKeyOnlyIfNeeded = false // a click takes the keyboard; hovering never does
        appearance = NSAppearance(named: .darkAqua)
    }
}

/// Gives the keyboard back to the app in front without taking the panel off the screen.
/// macOS returns it only when the key window goes away, so an invisible one takes it and goes.
/// Hiding the panel itself blinked at the start of every close and stopped what was moving in it.
private final class KeyRelay {
    static let shared = KeyRelay()
    private lazy var window: NotchPanel = {
        let w = NotchPanel(frame: CGRect(x: 0, y: 0, width: 1, height: 1), level: 2)
        w.alphaValue = 0; w.ignoresMouseEvents = true; w.setAccessibilityElement(false)
        return w
    }()
    func giveBack(from p: NotchPanel) {
        window.setFrameOrigin(p.frame.origin)
        window.makeKeyAndOrderFront(nil)
        p.keyAllowed = false // or it would simply get it back
        window.orderOut(nil)
        p.keyAllowed = true
    }
}

final class NotchHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Covers just the notch. macOS wakes the app only when the pointer or a dragged
/// file gets here, so nothing runs while the mouse moves elsewhere.
private final class Sensor: NSView {
    weak var owner: NotchWindow?
    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .URL])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.02).cgColor
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override func mouseEntered(with e: NSEvent) { owner?.pointerMoved(Pointer.location()) }
    override func mouseMoved(with e: NSEvent) { owner?.pointerMoved(Pointer.location()) }
    override func mouseExited(with e: NSEvent) { owner?.pointerLeft() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { owner?.open() }
    override func scrollWheel(with e: NSEvent) { owner?.scrolledClosed(e) }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { owner?.dragEntered(); return .copy }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        DragFiles.drop(at: nil)
    }
}

final class NotchWindow {
    let screen: NSScreen
    let model: NotchModel
    let panel: NotchPanel
    private let sensor: NotchPanel
    private var dwell: DispatchWorkItem?
    private var outsideSince: Date?
    private var entered = false
    private var armed = true // after closing, the pointer must leave before it can open again
    private var poll: Timer?
    private var clicks: Any?
    private var scroll: Any?
    private var swipe: CGFloat = 0
    private var hotSince = Date.now
    private var cardUntil: Date? // while a question is up
    private var dropped: Date?   // when a dragged file was let go
    private var openedAt = Date.now
    private var waiting: [NSEvent] = [] // typed before the search field was ready

    init(screen: NSScreen) {
        self.screen = screen
        model = NotchModel(screen: screen)
        let size = CGSize(width: Metrics.width + Metrics.shadow * 2, height: Metrics.height(model, dock: true) + Metrics.shadow)
        let frame = CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
        panel = NotchPanel(frame: frame, level: 3)
        panel.ignoresMouseEvents = true
        panel.setAccessibilityLabel("Uyy Çentuğum!")
        sensor = NotchPanel(frame: .init(x: 0, y: 0, width: 1, height: 1), level: 2)
        sensor.keyAllowed = false
        let host = NotchHost(rootView: NotchView(model: model))
        host.safeAreaRegions = []
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(frame, display: true)
        let s = Sensor()
        s.owner = self
        sensor.contentView = s
        sensor.setFrame(hotZone, display: true)
        sensor.orderFrontRegardless()
        panel.orderFrontRegardless()
        model.close = { [weak self] in self?.close() }
        model.expand = { [weak self] in self?.open() }
        model.openFrame = { [weak self] in self?.openZone ?? .zero }
        model.hasKeyboard = { [weak self] in self?.panel.isKeyWindow ?? false }
        model.typing = { [weak self] in self?.isTyping ?? false }
    }

    var sensorFrame: CGRect { sensor.frame }
    func dispose() { stopWatching(); dwell?.cancel(); [panel, sensor].forEach { $0.orderOut(nil); $0.close() } }

    /// Where the pointer opens the notch. One extra point covers the very screen edge.
    private var hotZone: CGRect {
        let f = screen.frame, w = model.closedSize.width, h = model.closedSize.height
        return CGRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h + 1)
    }
    private var openZone: CGRect {
        let h = Metrics.height(model, dock: Settings.shared.showDock)
        return CGRect(x: screen.frame.midX - Metrics.width / 2, y: screen.frame.maxY - h, width: Metrics.width, height: h + 1)
    }

    private var peekZone: CGRect {
        let h = Metrics.peek.height + (model.hasNotch ? model.closedSize.height : 0)
        return CGRect(x: screen.frame.midX - Metrics.peek.width / 2, y: screen.frame.maxY - h, width: Metrics.peek.width, height: h + 1)
    }
    var displayID: CGDirectDisplayID? { screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }

    /// Scrolling on the closed notch changes the sound; it should not open it as well.
    func scrolledClosed(_ e: NSEvent) {
        guard Settings.shared.notchScroll, !model.open, NotchScroll.amount(e) != 0 else { return }
        holdClosed()
        NotchScroll.handle(e, screen: displayID)
    }
    func holdClosed() { armed = false; dwell?.cancel(); dwell = nil; if model.hinting { model.hinting = false } }

    func pointerLeft() {
        armed = true
        dwell?.cancel(); dwell = nil
        if model.hinting { model.hinting = false }
    }

    func pointerMoved(_ p: CGPoint) {
        guard !model.open, !model.peek else { return }
        guard hotZone.contains(p) else { pointerLeft(); return }
        guard armed, dwell == nil, Pointer.buttons() == 0 else { return }
        wait(Settings.shared.hoverDelay) { [weak self] in
            guard let self else { return }
            if self.hotZone.contains(Pointer.location()) { if self.canPeek { self.peek() } else { self.open() } }
        }
    }

    private var canPeek: Bool {
        let s = Settings.shared
        return s.miniPlayer && s.toured && Activities.shared.tab == nil && (Media.shared.track?.playing == true || Meetings.shared.phase != nil) || Recorder.shared.on
    }
    /// The small card. Staying on the notch opens the rest.
    func peek() {
        guard !model.open, !model.peek else { return }
        Notches.shared.closeAll(except: self)
        Activities.shared.clear()
        hotSince = .now; outsideSince = nil
        panel.ignoresMouseEvents = false
        model.peek = true
        Haptic.tap()
        startWatching()
    }

    /// A card that comes by itself, to ask something. It leaves if nobody looks at it.
    func showCard() {
        guard !model.open, !model.peek else { return }
        Activities.shared.clear()
        outsideSince = nil; cardUntil = .now + 15
        panel.ignoresMouseEvents = false
        model.peek = true
        startWatching()
    }

    func dragEntered() {
        guard !model.open, dwell == nil else { return }
        wait(0.12) { [weak self] in
            guard let self, self.hotZone.contains(Pointer.location()) else { return }
            if !DragFiles.current().isEmpty, !DragFiles.onlyApps, Settings.shared.visibleTabs.contains(.shelf) { Settings.shared.lastTab = .shelf }
            self.model.receiving = true
            self.open()
        }
    }

    private func wait(_ s: Double, _ then: @escaping () -> Void) {
        model.hinting = true
        let item = DispatchWorkItem { [weak self] in self?.dwell = nil; self?.model.hinting = false; then() }
        dwell = item
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: item)
    }

    func open(keyboard: Bool = false) {
        guard !model.open else { return }
        dwell?.cancel(); dwell = nil; model.hinting = false
        if model.peek { stopWatching(); model.peek = false; cardUntil = nil; UpdateAsk.shared.done() }
        dropped = nil
        if !model.holds { model.adding = nil }
        Notches.shared.closeAll(except: self)
        Snapper.shared.update()
        if !keyboard, !model.receiving, let t = Activities.shared.tab ?? (Settings.shared.smartTab ? SmartTab.pick() : nil), Settings.shared.visibleTabs.contains(t) { Settings.shared.lastTab = t }
        Activities.shared.clear()
        SystemControls.shared.refresh()
        Dock.shared.refresh()
        Agenda.shared.refresh()
        outsideSince = nil; openedAt = .now
        entered = !keyboard
        panel.ignoresMouseEvents = false
        model.keyboard = keyboard
        Clipboard.shared.selection = keyboard ? 0 : nil
        if Settings.shared.opens < 100 { Settings.shared.opens += 1 }
        model.open = true
        if keyboard { panel.makeKeyAndOrderFront(nil) }
        if !keyboard { Haptic.tap() }
        startWatching()
    }

    func close() {
        guard model.open || model.peek else { return }
        stopWatching()
        Flyout.shared.hide()
        ScrollTarget.current = nil
        waiting = []
        if panel.isKeyWindow { panel.makeFirstResponder(nil); KeyRelay.shared.giveBack(from: panel) }
        model.open = false
        model.peek = false
        if cardUntil != nil { cardUntil = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { UpdateAsk.shared.done() } } // after it has gone
        model.pinned = false
        model.receiving = false
        armed = !hotZone.contains(Pointer.location())
        panel.ignoresMouseEvents = true
        // Whatever was being added leaves with the panel. Swapping it now would show the tab under it on the way out.
        if !model.holds, model.adding != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in if let m = self?.model, !m.open, !m.holds { m.adding = nil } }
        }
    }

    /// Everything here exists only while the panel is open.
    private func startWatching() {
        var tick = 0
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.checkOutside()
            tick += 1
            if tick % 20 == 0, [.controls, .media].contains(Settings.shared.lastTab) { SystemControls.shared.refresh() }
        }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        poll = t
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.clickedOutside(Pointer.location()) }
        scroll = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, e.window === self.panel else { return e }
            if self.hotZone.contains(Pointer.location()), Settings.shared.notchScroll { NotchScroll.handle(e, screen: self.displayID); return nil }
            if let t = ScrollTarget.current, abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX) { let d = NotchScroll.amount(e); if d != 0 { t.scroll(d) }; return nil }
            return self.swiped(e) ? nil : e
        }
    }
    private func stopWatching() {
        poll?.invalidate(); poll = nil
        [clicks, scroll].compactMap { $0 }.forEach(NSEvent.removeMonitor)
        clicks = nil; scroll = nil
    }

    /// Two-finger sideways swipe changes tab, once per gesture.
    private func swiped(_ e: NSEvent) -> Bool {
        guard model.open, model.adding == nil, e.hasPreciseScrollingDeltas, Settings.shared.toured else { return false }
        let strip = overStrip(Pointer.location())
        guard strip || Settings.shared.lastTab != .shelf else { return false }
        if e.phase == .began { swipe = 0 }
        guard e.momentumPhase == [], abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY), swipe.isFinite else { return false }
        swipe += e.scrollingDeltaX
        if abs(swipe) > 50 {
            if strip { Settings.shared.stepStrip(swipe < 0 ? 1 : -1) } else { Notches.shared.step(swipe < 0 ? 1 : -1) }
            swipe = .infinity
        }
        return true
    }
    /// The strip has pages of its own, so a swipe there is about them.
    private func overStrip(_ p: CGPoint) -> Bool {
        let s = Settings.shared, z = openZone
        return s.showDock && s.strips.count > 1 && z.contains(p) && p.y < z.minY + Metrics.margin + Metrics.dock
    }

    private var isTyping: Bool {
        panel.isKeyWindow && ((panel.firstResponder as? NSText)?.string.isEmpty == false)
    }

    private func checkOutside() {
        let p = Pointer.location()
        if model.peek, let until = cardUntil {
            if peekZone.contains(p) || Updates.shared.busy { cardUntil = max(until, .now + 4) } else if until < .now { close() }
            return
        }
        // Let go somewhere else, or given up: the three places are no longer needed.
        if model.receiving {
            if Pointer.buttons() != 0 { dropped = nil } else if let d = dropped { if Date.now.timeIntervalSince(d) > 0.5 { model.receiving = false; dropped = nil } } else { dropped = .now }
        }
        if model.peek {
            if hotZone.contains(p) { outsideSince = nil; if Date.now.timeIntervalSince(hotSince) > 0.7 { open() }; return }
            hotSince = .now
            if peekZone.insetBy(dx: -8, dy: -8).contains(p) { outsideSince = nil; return }
            if let t = outsideSince { if Date.now.timeIntervalSince(t) > 0.25 { close() } } else { outsideSince = .now }
            return
        }
        Flyout.shared.tick(p)
        if openZone.insetBy(dx: -14, dy: -14).contains(p) || Flyout.shared.holds(p) { entered = true; outsideSince = nil; takeKeyboard(); return }
        guard entered, Settings.shared.toured, !model.pinned, !model.holds, !isTyping, !Notches.shared.held, Pointer.buttons() == 0 else { outsideSince = nil; return }
        if let t = outsideSince { if Date.now.timeIntervalSince(t) > 0.3 { close() } } else { outsideSince = .now }
    }

    /// Lets the user just start typing. Never while they are writing somewhere else.
    private func takeKeyboard() {
        guard Settings.shared.typeToSearch, !panel.isKeyWindow, !model.pinned, !Notches.shared.held, Pointer.buttons() == 0,
              Date.now.timeIntervalSince(openedAt) > 0.35, Keys.idle() > 1.5 else { return }
        panel.makeKey()
    }

    /// Typing with no field focused: opens the right field, then hands it every key in order.
    func type(_ e: NSEvent) {
        waiting.append(e)
        guard waiting.count == 1 else { return }
        if Settings.shared.lastTab == .clipboard { Clipboard.shared.focus += 1 } else { model.adding = .search }
        deliver(0)
    }
    /// What those keys spell, with Backspace taken into account.
    static func text(_ keys: [(code: UInt16, chars: String)]) -> String {
        keys.reduce(into: "") { s, k in
            if k.code == UInt16(kVK_Delete) { if !s.isEmpty { s.removeLast() } } else if k.chars.unicodeScalars.allSatisfy({ $0.value >= 32 && !(0xF700...0xF8FF).contains($0.value) }) { s += k.chars }
        }
    }
    var isWaiting: Bool { !waiting.isEmpty }
    private func deliver(_ n: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard let self, !self.waiting.isEmpty else { return }
            guard let t = self.panel.firstResponder as? NSTextView else { if n < 25 { self.deliver(n + 1) } else { self.waiting = [] }; return }
            let typed = Self.text(self.waiting.map { ($0.keyCode, $0.characters ?? "") })
            self.waiting = []
            t.insertText(typed, replacementRange: NSRange(location: (t.string as NSString).length, length: 0))
        }
    }

    func clickedOutside(_ p: CGPoint) {
        if model.peek { if cardUntil == nil, !peekZone.contains(p) { close() }; return }
        if Flyout.shared.holds(p) { return }
        if model.open, !model.pinned, !model.holds, !Notches.shared.held, !openZone.contains(p) { close() }
    }
}

/// One notch per screen, plus the keyboard and shortcut handling they share.
final class Notches {
    static let shared = Notches()
    private(set) var windows: [NotchWindow] = []
    private var menuDepth = 0
    private var modal = false
    private var hotKeys: [EventHotKeyRef] = []
    private var handlerInstalled = false
    var held: Bool { menuDepth > 0 || modal }
    var current: NotchWindow? { windows.first { $0.model.open } }

    func start() {
        rebuild()
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in self.rebuild() }
        nc.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { _ in self.menuDepth += 1 }
        nc.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { _ in self.menuDepth = max(0, self.menuDepth - 1) }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { self.key($0) ? nil : $0 }
        updateShortcut()
    }

    func rebuild() {
        windows.forEach { $0.dispose() }
        windows = NSScreen.screens.filter { $0.safeAreaInsets.top > 0 || Settings.shared.showOnExternal }.map(NotchWindow.init)
    }

    func closeAll(except w: NotchWindow? = nil) { windows.filter { $0 !== w }.forEach { $0.close() } }

    /// Opens on the screen with the pointer, or closes if already open there.
    func toggle(_ tab: Tab? = nil) {
        let s = Settings.shared
        if let c = current {
            if let tab, s.lastTab != tab || c.model.adding != nil { c.model.adding = nil; s.lastTab = tab } else { c.close() }
            return
        }
        if let tab, s.visibleTabs.contains(tab) { s.lastTab = tab }
        openHere()
    }
    /// Shows a question on the screen the user is on.
    func showCard() {
        let p = Pointer.location()
        (windows.first { NSMouseInRect(p, $0.screen.frame, false) } ?? windows.first)?.showCard()
    }
    func openHere() {
        let p = Pointer.location()
        (windows.first { NSMouseInRect(p, $0.screen.frame, false) } ?? windows.first)?.open(keyboard: true)
    }
    /// Opens one of the special screens, or closes it if it is already there.
    func present(_ k: AddKind) {
        if let c = current {
            if c.model.adding == k { c.close(); return }
            c.model.adding = k; c.panel.makeKeyAndOrderFront(nil)
        } else { openHere(); current?.model.adding = k }
    }
    func step(_ by: Int) {
        let s = Settings.shared, v = s.visibleTabs
        guard let i = v.firstIndex(of: s.lastTab), v.indices.contains(i + by) else { return }
        s.lastTab = v[i + by]
    }

    func key(_ e: NSEvent) -> Bool {
        guard let w = current, e.window === w.panel else { return false }
        let s = Settings.shared
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if e.keyCode == UInt16(kVK_Escape), mods.isEmpty { if w.model.adding != nil { w.model.adding = nil } else { w.close() }; return true }
        if mods == .option, let i = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9].firstIndex(of: Int(e.keyCode)), s.showDock, s.pins.indices.contains(i) {
            Dock.shared.open(s.pins[i]); w.model.dismiss(after: 0.05); return true
        }
        if mods == .command {
            if let n = e.charactersIgnoringModifiers.flatMap({ Int($0) }), s.visibleTabs.indices.contains(n - 1) { w.model.adding = nil; s.lastTab = s.visibleTabs[n - 1]; return true }
            if e.charactersIgnoringModifiers == "," { w.close(); SettingsWindow.show(); return true }
        }
        if w.model.adding == .search, mods == .command, [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(e.keyCode)), Search.shared.reveal(w.model) { return true }
        if w.model.adding == .search, mods.isEmpty {
            switch Int(e.keyCode) {
            case kVK_DownArrow: Search.shared.move(1); return true
            case kVK_UpArrow: Search.shared.move(-1); return true
            case kVK_Return, kVK_ANSI_KeypadEnter: Search.shared.run(w.model); return true
            default: break
            }
        }
        // 1 to 9 paste the numbered cards, when the history was opened with its shortcut.
        if mods.isEmpty, w.model.numbered(s), let n = e.charactersIgnoringModifiers.flatMap({ Int($0) }), n > 0, Clipboard.shared.filtered.indices.contains(n - 1), !w.isWaiting {
            Haptic.tap()
            Clipboard.shared.deliver(Clipboard.shared.filtered[n - 1], w.model, paste: true); return true
        }
        if mods.subtracting(.shift).isEmpty, w.isWaiting { w.type(e); return true }
        if s.typeToSearch, s.toured, w.model.adding == nil, mods.subtracting(.shift).isEmpty, !(w.panel.firstResponder is NSText),
           let c = e.characters, c.count == 1, let ch = c.first, ch.isLetter || ch.isNumber { w.type(e); return true }
        if w.model.adding == nil, mods.isEmpty, s.lastTab == .clipboard, s.visibleTabs.contains(.clipboard) {
            let b = Clipboard.shared, i = b.selection ?? -1
            switch Int(e.keyCode) {
            case kVK_DownArrow: b.select(i < 0 ? 0 : i + 4); return true
            case kVK_UpArrow: b.select(i - 4); return true
            case kVK_RightArrow where b.query.isEmpty: b.select(i + 1); return true
            case kVK_LeftArrow where b.query.isEmpty: b.select(i - 1); return true
            case kVK_Return, kVK_ANSI_KeypadEnter: if b.selected != nil { b.submit += 1; return true }
            default: break
            }
        }
        if mods == .command, e.charactersIgnoringModifiers == "z", s.lastTab == .clipboard, Clipboard.shared.deleted != nil { Clipboard.shared.undoDelete(); return true }
        if mods == .command, e.charactersIgnoringModifiers == "z", UndoOffer.shared.current != nil { UndoOffer.shared.perform(); return true }
        if e.keyCode == UInt16(kVK_Tab), mods.contains(.control), let i = s.visibleTabs.firstIndex(of: s.lastTab) {
            let n = s.visibleTabs.count
            s.lastTab = s.visibleTabs[(i + (mods.contains(.shift) ? n - 1 : 1)) % n]
            return true
        }
        return false
    }

    /// Lets the user pick apps without the panel closing under them.
    func pickApps(multiple: Bool, _ done: @escaping ([URL]) -> Void) {
        let o = NSOpenPanel()
        o.directoryURL = URL(fileURLWithPath: "/Applications")
        o.allowedContentTypes = [.applicationBundle]
        o.allowsMultipleSelection = multiple
        o.prompt = multiple ? L("Ekle") : L("Seç")
        o.message = multiple ? L("Eklenecek uygulamaları seç") : L("Yerine geçecek uygulamayı seç")
        o.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        modal = true
        NSApp.activate(ignoringOtherApps: true)
        o.begin { r in
            self.modal = false
            if r == .OK { done(o.urls) }
        }
    }

    // MARK: Global shortcuts

    private func pressed(_ id: UInt32) {
        switch id {
        case 1: toggle()
        case 2: toggle(.clipboard)
        case 3: present(.search)
        case 4: SelectedText.shared.start()
        case 5: PasteQueue.shared.toggle()
        case 6: present(.note)
        default: Snapper.shared.key(id)
        }
    }

    func updateShortcut() {
        hotKeys.forEach { UnregisterEventHotKey($0) }
        hotKeys = []
        guard Settings.shared.shortcutEnabled else { return }
        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                DispatchQueue.main.async { Notches.shared.pressed(id.id) }
                return noErr
            }, 1, &spec, nil, nil)
            handlerInstalled = true
        }
        let plain = controlKey | optionKey
        var keys = [(UInt32(1), kVK_ANSI_N, plain), (2, kVK_ANSI_V, plain), (3, kVK_ANSI_F, plain), (4, kVK_ANSI_C, plain), (5, kVK_ANSI_S, plain), (6, kVK_ANSI_K, plain)]
        if Snapper.shared.active, !Snapper.rivalRunning { keys += [(10, kVK_LeftArrow, plain), (11, kVK_RightArrow, plain), (12, kVK_UpArrow, plain), (13, kVK_DownArrow, plain), (14, kVK_LeftArrow, plain | cmdKey), (15, kVK_RightArrow, plain | cmdKey)] }
        for (id, code, mods) in keys {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(code), UInt32(mods), EventHotKeyID(signature: 0x434E544B, id: id), GetApplicationEventTarget(), 0, &ref)
            if let ref { hotKeys.append(ref) }
        }
    }
}
