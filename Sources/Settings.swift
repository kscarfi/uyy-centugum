import AppKit
import ServiceManagement
import SwiftUI

enum Tab: String, CaseIterable, Codable, Identifiable {
    case today, media, clipboard, shelf, controls, claude
    var id: String { rawValue }
    var title: String {
        switch self {
        case .today: L("Bugün")
        case .shelf: L("Raf")
        case .media: L("Müzik")
        case .clipboard: L("Pano")
        case .controls: L("Kontroller")
        case .claude: "Claude"
        }
    }
    var icon: String {
        switch self {
        case .today: "calendar"
        case .shelf: "tray.full"
        case .media: "music.note"
        case .clipboard: "doc.on.clipboard"
        case .controls: "switch.2"
        case .claude: Brand.claude.rawValue
        }
    }
}

struct TabSlot: Codable, Identifiable, Equatable {
    var tab: Tab
    var visible = true
    var id: String { tab.id }
}

/// One set of icons in the strip, such as work or home.
struct Strip: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var pins: [Pin]
}

/// User preferences, saved to UserDefaults as they change.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var tabs: [TabSlot] { didSet { save(tabs, "tabs") } }
    /// Never empty.
    @Published var strips: [Strip] { didSet { save(strips, "strips") } }
    @Published private(set) var stripID: UUID { didSet { d.set(stripID.uuidString, forKey: "strip") } }
    private(set) var stripDirection: CGFloat = 1
    var stripIndex: Int { strips.firstIndex { $0.id == stripID } ?? 0 }
    /// What is in the strip on screen.
    var pins: [Pin] {
        get { strips[stripIndex].pins }
        set { strips[stripIndex].pins = newValue }
    }
    /// Everything in every strip, the one on screen first.
    var allPins: [Pin] {
        var seen = Set<String>()
        return (pins + strips.flatMap(\.pins)).filter { seen.insert($0.id).inserted }
    }
    /// Which way the next tab change should slide.
    private(set) var direction: CGFloat = 1
    @Published var lastTab: Tab { willSet {
        let v = visibleTabs
        direction = (v.firstIndex(of: newValue) ?? 0) >= (v.firstIndex(of: lastTab) ?? 0) ? 1 : -1
    } didSet { d.set(lastTab.rawValue, forKey: "lastTab"); if lastTab != oldValue, Notches.shared.current != nil { Haptic.tap() } } }
    @Published var hoverDelay: Double { didSet { d.set(hoverDelay, forKey: "hoverDelay") } }
    @Published var showOnExternal: Bool { didSet { d.set(showOnExternal, forKey: "showOnExternal") } }
    @Published var showDock: Bool { didSet { d.set(showDock, forKey: "showDock") } }
    @Published var showWings: Bool { didSet { d.set(showWings, forKey: "showWings") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var shortcutEnabled: Bool { didSet { d.set(shortcutEnabled, forKey: "shortcutEnabled") } }
    @Published var clipLimit: Int { didSet { d.set(clipLimit, forKey: "clipLimit") } }
    @Published var clipPersist: Bool { didSet { d.set(clipPersist, forKey: "clipPersist") } }
    @Published var clipPaused: Bool { didSet { d.set(clipPaused, forKey: "clipPaused") } }
    @Published var autoPaste: Bool { didSet { d.set(autoPaste, forKey: "autoPaste") } }
    @Published var opens: Int { didSet { d.set(opens, forKey: "opens") } }
    /// The short tour has been seen or skipped.
    @Published var toured: Bool { didSet { d.set(toured, forKey: "toured") } }
    /// Used the app before the tour existed.
    let veteran: Bool

    // Interaction and helpers
    @Published var hoverTabs: Bool { didSet { d.set(hoverTabs, forKey: "hoverTabs") } }
    @Published var previews: Bool { didSet { d.set(previews, forKey: "previews") } }
    @Published var miniPlayer: Bool { didSet { d.set(miniPlayer, forKey: "miniPlayer") } }
    @Published var notchScroll: Bool { didSet { d.set(notchScroll, forKey: "notchScroll") } }
    @Published var typeToSearch: Bool { didSet { d.set(typeToSearch, forKey: "typeToSearch") } }
    @Published var smartTab: Bool { didSet { d.set(smartTab, forKey: "smartTab") } }
    @Published var meetingAlerts: Bool { didSet { d.set(meetingAlerts, forKey: "meetingAlerts") } }
    @Published var catchShots: Bool { didSet { d.set(catchShots, forKey: "catchShots") } }
    @Published var windowSnap: Bool { didSet { d.set(windowSnap, forKey: "windowSnap") } }
    // News in the notch
    @Published var deviceNews: Bool { didSet { d.set(deviceNews, forKey: "deviceNews") } }
    @Published var diskNews: Bool { didSet { d.set(diskNews, forKey: "diskNews") } }
    @Published var netNews: Bool { didSet { d.set(netNews, forKey: "netNews") } }
    @Published var limitAlerts: Bool { didSet { d.set(limitAlerts, forKey: "limitAlerts") } }
    @Published var menuIcon: Bool { didSet { d.set(menuIcon, forKey: "menuIcon"); MenuIcon.shared.update() } }
    @Published var autoUpdate: Bool { didSet { d.set(autoUpdate, forKey: "autoUpdate") } }
    @Published var habits: Habits { didSet { save(habits, "habits") } }
    @Published var snippets: [Snippet] { didSet { save(snippets, "snippets") } }
    @Published var notes: [Note] { didSet { save(notes, "notes") } }

    var visibleTabs: [Tab] { tabs.filter(\.visible).map(\.tab) }

    private init() {
        d.register(defaults: ["hoverDelay": 0.2, "showOnExternal": true, "showDock": true, "showWings": true,
                              "haptics": true, "shortcutEnabled": true, "clipLimit": 60, "clipPersist": true,
                              "hoverTabs": true, "previews": true, "miniPlayer": true, "notchScroll": true, "typeToSearch": true, "meetingAlerts": true, "catchShots": true, "windowSnap": true,
                              "deviceNews": true, "diskNews": true, "netNews": true, "limitAlerts": true, "autoUpdate": true])
        var slots = (d.data(forKey: "tabs")).flatMap { try? JSONDecoder().decode([TabSlot].self, from: $0) } ?? []
        for t in Tab.allCases where !slots.contains(where: { $0.tab == t }) { slots.append(TabSlot(tab: t)) }
        tabs = slots
        var all = d.data(forKey: "strips").flatMap { try? JSONDecoder().decode([Strip].self, from: $0) } ?? []
        if all.isEmpty { // before 2.3 there was one strip
            let old = d.data(forKey: "pins").flatMap { try? JSONDecoder().decode([Pin].self, from: $0) }
                ?? (d.stringArray(forKey: "apps") ?? Settings.defaultApps()).map(Pin.app)
            all = [Strip(name: L("Genel"), pins: old)]
        }
        strips = all
        let shown = d.string(forKey: "strip").flatMap(UUID.init(uuidString:))
        stripID = all.first { $0.id == shown }?.id ?? all[0].id
        lastTab = Tab(rawValue: d.string(forKey: "lastTab") ?? "") ?? .media
        hoverDelay = d.double(forKey: "hoverDelay")
        showOnExternal = d.bool(forKey: "showOnExternal")
        showDock = d.bool(forKey: "showDock")
        showWings = d.bool(forKey: "showWings")
        haptics = d.bool(forKey: "haptics")
        shortcutEnabled = d.bool(forKey: "shortcutEnabled")
        clipLimit = d.integer(forKey: "clipLimit")
        clipPersist = d.bool(forKey: "clipPersist")
        clipPaused = d.bool(forKey: "clipPaused")
        autoPaste = d.bool(forKey: "autoPaste")
        opens = d.integer(forKey: "opens")
        toured = d.bool(forKey: "toured")
        veteran = d.bool(forKey: "welcomed")
        deviceNews = d.bool(forKey: "deviceNews")
        diskNews = d.bool(forKey: "diskNews")
        netNews = d.bool(forKey: "netNews")
        limitAlerts = d.bool(forKey: "limitAlerts")
        autoUpdate = d.bool(forKey: "autoUpdate")
        menuIcon = d.bool(forKey: "menuIcon")
        habits = d.data(forKey: "habits").flatMap { try? JSONDecoder().decode(Habits.self, from: $0) } ?? Habits()
        hoverTabs = d.bool(forKey: "hoverTabs")
        previews = d.bool(forKey: "previews")
        miniPlayer = d.bool(forKey: "miniPlayer")
        notchScroll = d.bool(forKey: "notchScroll")
        typeToSearch = d.bool(forKey: "typeToSearch")
        smartTab = d.bool(forKey: "smartTab")
        meetingAlerts = d.bool(forKey: "meetingAlerts")
        catchShots = d.bool(forKey: "catchShots")
        windowSnap = d.bool(forKey: "windowSnap")
        snippets = d.data(forKey: "snippets").flatMap { try? JSONDecoder().decode([Snippet].self, from: $0) } ?? []
        notes = d.data(forKey: "notes").flatMap { try? JSONDecoder().decode([Note].self, from: $0) } ?? []
    }

    private func save<T: Encodable>(_ v: T, _ key: String) {
        if let data = try? JSONEncoder().encode(v) { d.set(data, forKey: key) }
    }

    private static func defaultApps() -> [String] {
        let ws = NSWorkspace.shared
        var urls: [URL?] = [ws.urlForApplication(withBundleIdentifier: "com.apple.finder"),
                            URL(string: "https://apple.com").flatMap { ws.urlForApplication(toOpen: $0) }]
        for id in ["com.anthropic.claudefordesktop", "com.spotify.client", "com.apple.Notes", "com.apple.iCal"] {
            urls.append(ws.urlForApplication(withBundleIdentifier: id))
        }
        return urls.compactMap { $0?.path }
    }

    // MARK: Strip

    /// Adds, or moves if already there.
    func add(_ new: [Pin], at index: Int? = nil) {
        var i = min(index ?? pins.count, pins.count), p = pins
        for n in new {
            if let old = p.firstIndex(where: { $0.id == n.id }) { p.remove(at: old); if old < i { i -= 1 } }
            p.insert(n, at: min(i, p.count))
            i += 1
        }
        pins = p
    }
    func addApps(_ urls: [URL], at index: Int? = nil) { add(urls.filter { $0.pathExtension == "app" }.map { Pin.app($0.path) }, at: index) }
    func remove(_ p: Pin) {
        guard let i = pins.firstIndex(where: { $0.id == p.id }) else { return }
        pins.remove(at: i)
        let from = stripID
        UndoOffer.shared.offer(L("\(p.name) kaldırıldı")) { [weak self] in self?.show(from); self?.add([p], at: i) }
    }
    func rename(_ id: String, to name: String) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, let i = pins.firstIndex(where: { $0.id == id }) { pins[i].name = t }
    }
    func move(_ p: Pin, to i: Int) {
        guard let old = pins.firstIndex(where: { $0.id == p.id }), pins.indices.contains(i), i != old else { return }
        Haptic.tap()
        var q = pins; q.insert(q.remove(at: old), at: i); pins = q
    }
    func move(_ p: Pin, by step: Int) { if let i = pins.firstIndex(where: { $0.id == p.id }) { move(p, to: i + step) } }
    func replace(_ p: Pin) {
        Notches.shared.pickApps(multiple: false) { [self] urls in
            guard let u = urls.first, let i = pins.firstIndex(where: { $0.id == p.id }) else { return }
            let n = Pin.app(u.path)
            if !pins.contains(where: { $0.id == n.id }) { pins[i] = n }
        }
    }

    // MARK: Several strips

    func show(_ id: UUID) {
        guard id != stripID, let n = strips.firstIndex(where: { $0.id == id }) else { return }
        stripDirection = n > stripIndex ? 1 : -1
        stripID = id
        Haptic.tap()
    }
    /// A swipe past the last one does nothing.
    @discardableResult func stepStrip(_ by: Int) -> Bool {
        let n = stripIndex + by
        guard strips.indices.contains(n) else { return false }
        show(strips[n].id)
        return true
    }
    func addStrip(_ name: String) {
        let s = Strip(name: Self.stripName(name, among: strips.map(\.name)), pins: [])
        strips.append(s)
        show(s.id)
    }
    func renameStrip(_ id: UUID, to name: String) {
        guard let i = strips.firstIndex(where: { $0.id == id }) else { return }
        strips[i].name = Self.stripName(name, among: strips.filter { $0.id != id }.map(\.name))
    }
    func removeStrip(_ id: UUID) {
        guard strips.count > 1, let i = strips.firstIndex(where: { $0.id == id }) else { return }
        let s = strips[i]
        if id == stripID { show(strips[i == 0 ? 1 : i - 1].id) }
        strips.remove(at: i)
        UndoOffer.shared.offer(L("\(s.name) şeridi silindi")) { [weak self] in
            guard let self else { return }
            self.strips.insert(s, at: min(i, self.strips.count)); self.show(s.id)
        }
    }
    func move(_ p: Pin, toStrip id: UUID) {
        guard id != stripID, let n = strips.firstIndex(where: { $0.id == id }) else { return }
        pins.removeAll { $0.id == p.id }
        if !strips[n].pins.contains(where: { $0.id == p.id }) { strips[n].pins.append(p) }
        Haptic.tap()
    }
    static func stripName(_ s: String, among taken: [String]) -> String {
        let t = String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24)), base = t.isEmpty ? L("Yeni Şerit") : t
        var n = 2, out = base
        while taken.contains(out) { out = "\(base) \(n)"; n += 1 }
        return out
    }

    // MARK: Launch at login

    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns a message for the user when it could not be changed.
    func setLaunchAtLogin(_ on: Bool) -> String? {
        if on && !Bundle.main.bundlePath.hasPrefix("/Applications/") && !Bundle.main.bundlePath.hasPrefix(NSHomeDirectory() + "/Applications/") {
            return L("Önce Çentuğum'u Uygulamalar klasörüne taşı, sonra oradan açıp tekrar dene.")
        }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            return L("macOS izin vermedi: \(error.localizedDescription)")
        }
        objectWillChange.send()
        if on && SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return L("Açılan Sistem Ayarları sayfasında Uyy Çentuğum! seçeneğini etkinleştir.")
        }
        return nil
    }
}
