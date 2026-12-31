import AppKit
import AVFoundation
import SwiftUI

// MARK: Screen recording

/// Records with macOS's own tool. One process while recording, nothing otherwise.
final class Recorder: ObservableObject {
    static let shared = Recorder()
    @Published private(set) var since: Date?
    var on: Bool { since != nil }
    private var process: Process?
    private var input: Pipe?
    private var file: URL?
    static var folder = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]

    /// The number macOS's tool gives a display: the main one is 1.
    static func number(of id: CGDirectDisplayID?) -> Int {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        guard let id, CGGetActiveDisplayList(16, &ids, &n) == .success else { return 1 }
        return (ids.prefix(Int(n)).firstIndex(of: id) ?? 0) + 1
    }
    static func name(_ now: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        return L("Ekran Kaydı ") + String(format: "%04d-%02d-%02d %02d.%02d.%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!) + ".mov"
    }

    func toggle(display: CGDirectDisplayID?) { on ? stop() : start(display: display) }
    func start(display: CGDirectDisplayID?) {
        guard !on else { return }
        guard CGPreflightScreenCaptureAccess() else {
            // macOS asks the first time. After a no, only System Settings can change it.
            if !CGRequestScreenCaptureAccess(), UserDefaults.standard.bool(forKey: "askedRecording") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }
            UserDefaults.standard.set(true, forKey: "askedRecording")
            Activities.shared.show(.message(icon: "record.circle", text: L("Kayıt için Ekran Kaydı iznini aç")), for: 5)
            return
        }
        let u = Self.folder.appendingPathComponent(Self.name(.now)), p = Process(), i = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-v", "-D", String(Self.number(of: display)), u.path]
        p.standardInput = i // the tool stops when it reads something, so this stays open
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.ended(u) } }
        do { try p.run() } catch { Activities.shared.show(.message(icon: "exclamationmark.triangle.fill", text: L("Ekran kaydı başlatılamadı")), for: 3); return }
        process = p; input = i; file = u; since = .now
        Haptic.tap()
    }
    /// An interrupt is what ⌃C sends: the tool closes the film properly.
    func stop() { process?.interrupt() }
    /// While the app quits, there is no later.
    func finishNow() { guard let p = process, p.isRunning else { return }; p.interrupt(); let end = Date.now + 4; while p.isRunning, Date.now < end { usleep(50_000) } }

    private func ended(_ u: URL) {
        guard file == u else { return }
        process = nil; input = nil; file = nil; since = nil
        guard FileManager.default.fileExists(atPath: u.path) else { Activities.shared.show(.message(icon: "exclamationmark.triangle.fill", text: L("Ekran kaydı kaydedilemedi")), for: 4); return }
        Shots.shared.know(u.path)
        if Settings.shared.visibleTabs.contains(.shelf) {
            Shelf.shared.add([u])
            Activities.shared.show(.message(icon: "record.circle", text: L("Kayıt Rafta ve Filmler'de")), for: 5, tab: .shelf)
        } else { Activities.shared.show(.message(icon: "record.circle", text: L("Kayıt Filmler klasöründe")), for: 4) }
    }
    #if DEV
    func sample(_ d: Date?) { since = d }
    #endif
}

// MARK: Batteries

/// Battery levels of what is connected, read from macOS's own system report when Kontroller is opened.
final class Batteries: ObservableObject {
    static let shared = Batteries()
    struct Item: Identifiable, Equatable { let name: String, icon: String, level: Int; var id: String { name } }
    @Published private(set) var items: [Item] = []
    private var read = Date.distantPast
    #if DEV
    private var sampled = false
    func sample(_ i: [Item]) { sampled = true; items = i }
    #endif

    func refresh() {
        #if DEV
        if sampled { return }
        #endif
        guard Date.now.timeIntervalSince(read) > 60 else { return }
        read = .now
        DispatchQueue.global(qos: .utility).async {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            p.arguments = ["SPBluetoothDataType", "-json", "-timeout", "8"]
            p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let d = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let found = Self.parse(d)
            DispatchQueue.main.async { if found != self.items { self.items = found } }
        }
    }
    /// Earbuds report each side; the emptier one is what matters.
    static func parse(_ data: Data) -> [Item] {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let all = o["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        return all.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }.flatMap { d in
            d.compactMap { name, v -> Item? in
                guard let v = v as? [String: Any] else { return nil }
                let levels = ["device_batteryLevelMain", "device_batteryLevelLeft", "device_batteryLevelRight"].compactMap { (v[$0] as? String).flatMap { Int($0.filter(\.isNumber)) } }
                guard let l = levels.min(), (0...100).contains(l) else { return nil }
                return Item(name: name, icon: icon(name, v["device_minorType"] as? String ?? ""), level: l)
            }
        }.sorted { $0.name < $1.name }
    }
    private static func icon(_ name: String, _ kind: String) -> String {
        switch kind.lowercased() {
        case "mouse": name.lowercased().contains("magic") ? "magicmouse.fill" : "computermouse.fill"
        case "keyboard": "keyboard.fill"
        case "trackpad": "rectangle.and.hand.point.up.left.filled"
        case "gamepad", "joystick": "gamecontroller.fill"
        default: Devices.soundIcon(name, "headphones")
        }
    }
}

// MARK: Mirror

/// The camera, shown only to the user. It runs while the mirror is on screen and nothing is kept.
final class Mirror: ObservableObject {
    static let shared = Mirror()
    enum State: Equatable { case off, asking, denied, none, on }
    @Published private(set) var state = State.off
    @Published private(set) var cameras: [AVCaptureDevice] = []
    @Published private(set) var camera: String?
    let session = AVCaptureSession()
    private let work = DispatchQueue(label: "centik.ayna", qos: .userInitiated)
    private var wanted = false

    func start() {
        wanted = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: run()
        case .notDetermined:
            state = .asking
            AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { guard self.wanted else { return }; if ok { self.run() } else { self.state = .denied } } }
        default: state = .denied
        }
    }
    func stop() {
        wanted = false; state = .off
        work.async { [session] in
            if session.isRunning { session.stopRunning() }
            session.inputs.forEach(session.removeInput)
        }
    }
    func use(_ id: String) { UserDefaults.standard.set(id, forKey: "mirrorCamera"); if wanted { run() } }
    private func run() {
        cameras = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified).devices
        let saved = UserDefaults.standard.string(forKey: "mirrorCamera")
        guard let c = cameras.first(where: { $0.uniqueID == saved }) ?? AVCaptureDevice.default(for: .video) ?? cameras.first else { state = .none; return }
        camera = c.uniqueID
        work.async { [self] in
            guard let i = try? AVCaptureDeviceInput(device: c) else { DispatchQueue.main.async { if self.wanted { self.state = .none } }; return }
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            session.sessionPreset = .high
            if session.canAddInput(i) { session.addInput(i) }
            session.commitConfiguration()
            if !session.isRunning { session.startRunning() }
            DispatchQueue.main.async { if self.wanted { self.state = .on } else { self.stop() } }
        }
    }
    #if DEV
    func sample(_ s: State) { state = s }
    #endif
}

struct MirrorPane: View {
    @ObservedObject var model: NotchModel
    @ObservedObject private var mirror = Mirror.shared
    @ObservedObject private var agenda = Agenda.shared
    var body: some View {
        VStack(spacing: 8) {
            PaneHeader(title: L("Ayna"), model: model) {
                if mirror.cameras.count > 1 {
                    Menu { ForEach(mirror.cameras, id: \.uniqueID) { c in Button { mirror.use(c.uniqueID) } label: { if c.uniqueID == mirror.camera { Label(c.localizedName, systemImage: "checkmark") } else { Text(c.localizedName) } } } } label: { Text(L("Kamera")) }
                        .menuStyle(.borderlessButton).fixedSize()
                }
                if let e = agenda.next, let u = e.join, e.start.timeIntervalSinceNow < 900 { Button(L("Toplantıya Katıl")) { NSWorkspace.shared.open(u); model.adding = nil; model.dismiss() }.buttonStyle(PillButton(prominent: true)) }
            }
            ZStack {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card)
                switch mirror.state {
                case .on: CameraView(session: mirror.session).clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)).accessibilityLabel(L("Kamera görüntün"))
                case .off, .asking: ProgressView().controlSize(.small)
                case .denied: Empty(icon: "video.slash", title: L("Kamera izni kapalı"), detail: L("Görüntü yalnızca burada gösterilir, kaydedilmez.")) { Button(L("Ayarları Aç")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!); model.adding = nil; model.dismiss() }.buttonStyle(PillButton(prominent: true)) }
                case .none: Empty(icon: "video.slash", title: L("Kamera bulunamadı"), detail: L("Bir kamera bağlayıp tekrar dene."))
                }
            }
            .frame(width: mirror.state == .on ? 320 : nil).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { mirror.start() }
        .onDisappear { mirror.stop() }
        .onChange(of: model.open) { if !model.open { mirror.stop() } }
    }
}

private struct CameraView: NSViewRepresentable {
    let session: AVCaptureSession
    final class Preview: NSView {
        let film: AVCaptureVideoPreviewLayer
        init(_ s: AVCaptureSession) {
            film = AVCaptureVideoPreviewLayer(session: s)
            super.init(frame: .zero)
            wantsLayer = true
            film.videoGravity = .resizeAspectFill
            layer?.addSublayer(film)
        }
        required init?(coder: NSCoder) { nil }
        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            film.frame = bounds
            CATransaction.commit()
            if let c = film.connection, c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true }
        }
    }
    func makeNSView(context: Context) -> Preview { Preview(session) }
    func updateNSView(_ v: Preview, context: Context) { v.needsLayout = true }
}

// MARK: Menu bar icon

/// Off by default: the notch is the way in. Some people like to have both.
final class MenuIcon: NSObject {
    static let shared = MenuIcon()
    private var item: NSStatusItem?
    func update() {
        guard Settings.shared.menuIcon else { if let i = item { NSStatusBar.system.removeStatusItem(i) }; item = nil; return }
        guard item == nil else { return }
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        i.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Uyy Çentuğum!")
        i.button?.toolTip = "Uyy Çentuğum!"
        let m = NSMenu()
        for (t, a) in [(L("Paneli Aç"), #selector(panel)), (L("Ara…"), #selector(find)), (L("Pano Geçmişi"), #selector(clips)), (L("Hızlı Not…"), #selector(note))] { m.addItem(withTitle: t, action: a, keyEquivalent: "").target = self }
        m.addItem(.separator())
        m.addItem(withTitle: L("Güncellemeleri Denetle…"), action: #selector(updates), keyEquivalent: "").target = self
        m.addItem(withTitle: L("Ayarlar…"), action: #selector(settings), keyEquivalent: "").target = self
        m.addItem(.separator())
        m.addItem(withTitle: L("Çentuğum'dan Çık"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        i.menu = m
        item = i
    }
    /// Waits for the menu to go, or it would take the keyboard back from the panel.
    private func after(_ run: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: run) }
    @objc private func panel() { after { Notches.shared.toggle() } }
    @objc private func find() { after { Notches.shared.present(.search) } }
    @objc private func clips() { after { Notches.shared.toggle(.clipboard) } }
    @objc private func note() { after { Notches.shared.present(.note) } }
    @objc private func updates() { SettingsWindow.show(.general); Updates.shared.check() }
    @objc private func settings() { SettingsWindow.show() }
}

// MARK: Dropping a file on the notch

/// Three places a file can go, shown while it is being dragged.
struct DropTargets: View {
    @ObservedObject var model: NotchModel
    var body: some View {
        HStack(spacing: 10) {
            Target(icon: "tray.and.arrow.down.fill", title: L("Rafa koy"), detail: L("Sonra istediğin yere sürükle")) { model.receiving = false; return DragFiles.drop(at: nil) }
            Target(icon: "dot.radiowaves.left.and.right", title: "AirDrop", detail: L("Yakındaki bir aygıta gönder")) {
                let f = DragFiles.current(); model.close()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Shelf.shared.airDrop(f) }
                return !f.isEmpty
            }
            Target(icon: Brand.claude.rawValue, title: L("Claude'a sor"), detail: L("Yeni sohbet açılır, ⌘V ile eklersin")) {
                let f = DragFiles.current(); model.close()
                Claude.shared.ask(about: f)
                return !f.isEmpty
            }
        }
    }
    private struct Target: View {
        let icon: String, title: String, detail: String
        let run: () -> Bool
        @State private var over = false
        var body: some View {
            VStack(spacing: 6) {
                Glyph(icon, size: 28).foregroundStyle(over ? .white : Brand(rawValue: icon)?.tint ?? .white).frame(height: 40)
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(over ? .white : Theme.secondary).multilineTextAlignment(.center).lineLimit(2)
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(over ? Color.accentColor : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(style: .init(lineWidth: 1.5, dash: [6, 5])).foregroundStyle(.white.opacity(over ? 0 : 0.22)))
            .scaleEffect(over && !Motion.reduced ? 1.02 : 1)
            .contentShape(Rectangle())
            .onDrop(of: [.fileURL, .url], isTargeted: Binding(get: { over }, set: { if $0, !over { Haptic.tap() }; over = $0 })) { _ in Haptic.tap(); return run() }
            .animation(Motion.quick, value: over)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: Changing copied text on the way out

enum TextChange: String, CaseIterable, Identifiable {
    case plain, upper, lower, title, trim, line
    var id: String { rawValue }
    var name: String {
        switch self {
        case .plain: L("Biçimsiz")
        case .upper: L("BÜYÜK HARF")
        case .lower: L("küçük harf")
        case .title: L("İlk Harfler Büyük")
        case .trim: L("Fazla boşlukları temizle")
        case .line: L("Tek satır yap")
        }
    }
    /// Turkish letters decide how i and ı change.
    static func locale(_ s: String) -> Locale {
        s.contains(where: { "ığşİĞŞ".contains($0) }) || Locale.current.language.languageCode?.identifier == "tr" ? Locale(identifier: "tr") : Locale(identifier: "en")
    }
    func apply(_ s: String) -> String {
        let l = Self.locale(s)
        func squeeze(_ t: Substring) -> String { t.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{a0}" }).joined(separator: " ") }
        switch self {
        case .plain: return s
        case .upper: return s.uppercased(with: l)
        case .lower: return s.lowercased(with: l)
        case .title: return s.capitalized(with: l)
        case .trim: return s.split(separator: "\n", omittingEmptySubsequences: false).map(squeeze).joined(separator: "\n").replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        case .line: return s.split(whereSeparator: \.isNewline).map(squeeze).filter { !$0.isEmpty }.joined(separator: " ")
        }
    }
}
