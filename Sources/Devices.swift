import AppKit
import CoreAudio
import DiskArbitration
import IOKit
import Network

/// Tells when a monitor, mouse, keyboard, headset or disk comes or goes, and when the
/// internet drops. macOS calls us for each of these, so nothing is polled.
final class Devices {
    static let shared = Devices()

    struct News: Equatable {
        var icon: String, name: String, on: Bool
        var battery: Int?
        /// Said instead of "bağlandı" when that would not fit.
        var note: String?
        var words: String { note ?? (on ? L("bağlandı") : L("bağlantısı kesildi")) }
    }

    // MARK: What is worth saying

    /// Joins what happened within a moment: a dock brings a screen, a mouse and a keyboard at once.
    /// Something that left and came straight back is not news, and one name is said once.
    static func digest(_ all: [News]) -> [News] {
        var out: [News] = []
        for n in all {
            if let i = out.firstIndex(where: { $0.name == n.name }) {
                if out[i].on != n.on { out.remove(at: i) } else if n.battery != nil { out[i].battery = n.battery }
            } else { out.append(n) }
        }
        guard out.count > 2 else { return out }
        return [true, false].flatMap { on -> [News] in
            let g = out.filter { $0.on == on }
            guard g.count > 2 else { return g }
            return [News(icon: g[0].icon, name: g[0].name, on: on, note: L("ve \(g.count - 1) aygıt daha \(on ? L("bağlandı") : L("ayrıldı"))"))]
        }
    }
    /// A loose cable or a mouse that keeps dozing off would never stop talking.
    static func tooOften(_ past: [Date], now: Date) -> Bool { past.filter { now.timeIntervalSince($0) < 600 }.count >= 6 }

    private var pending: [News] = []
    private var flush: DispatchWorkItem?
    private var past: [String: [Date]] = [:]
    private var quietUntil = Date.distantPast

    func report(_ n: News, now: Date = .now) {
        guard now > quietUntil else { return }
        let times = (past[n.name] ?? []).filter { now.timeIntervalSince($0) < 600 } + [now]
        past[n.name] = times
        guard !Self.tooOften(times, now: now) else { return }
        pending.append(n)
        flush?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.tell() }
        flush = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: w)
    }
    private func tell() {
        let news = Self.digest(pending)
        pending = []
        for n in news {
            Activities.shared.show(.device(n), for: 2.8)
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: "\(n.name) \(n.words)", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }

    // MARK: Watching

    private var started = false
    func start() {
        guard !started else { return }
        started = true
        // Everything reconnects after sleep. That is not news.
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] { ws.addObserver(forName: n, object: nil, queue: .main) { _ in self.quietUntil = .distantFuture } }
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] { ws.addObserver(forName: n, object: nil, queue: .main) { _ in self.quietUntil = .now + 12 } }
        watchScreens()
        watchInputs()
        watchSound()
        watchDisks()
        watchInternet()
    }

    // MARK: Monitors

    private var screens: [CGDirectDisplayID: String] = [:]
    private func readScreens() -> [CGDirectDisplayID: String] {
        var out: [CGDirectDisplayID: String] = [:]
        for s in NSScreen.screens {
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID, CGDisplayIsBuiltin(id) == 0 else { continue }
            out[id] = s.localizedName
        }
        return out
    }
    private func watchScreens() {
        screens = readScreens()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [self] _ in
            let now = readScreens(), old = screens
            screens = now
            guard Settings.shared.deviceNews else { return }
            for (id, n) in now where old[id] == nil { report(News(icon: "display", name: n, on: true)) }
            for (id, n) in old where now[id] == nil { report(News(icon: "display", name: n, on: false)) }
        }
    }

    // MARK: Mice, keyboards, trackpads, game controllers

    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = [0, 0]
    /// One mouse shows up as several services; it is there while any of them is.
    private var services: [UInt64: String] = [:]
    private var inputs: [String: News] = [:]
    private var settled = false

    /// The symbol for an input device, or nil when it is not one people think of as a device.
    static func input(name: String, page: Int, usage: Int, transport: String, builtIn: Bool) -> String? {
        guard !builtIn, page == 1, transport.contains("USB") || transport.contains("Bluetooth") else { return nil }
        let n = name.lowercased()
        if n.contains("trackpad") || n.contains("touchpad") { return "rectangle.and.hand.point.up.left.filled" }
        if n.contains("keyboard") || n.contains("klavye") { return "keyboard.fill" }
        if n.contains("mouse") { return n.contains("magic") ? "magicmouse.fill" : "computermouse.fill" }
        return switch usage { case 2: "computermouse.fill"; case 6: "keyboard.fill"; case 4, 5: "gamecontroller.fill"; default: nil }
    }
    private func watchInputs() {
        guard let p = IONotificationPortCreate(kIOMainPortDefault) else { return }
        port = p
        IONotificationPortSetDispatchQueue(p, .main)
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOServiceAddMatchingNotification(p, kIOFirstMatchNotification, IOServiceMatching("IOHIDDevice"), { ctx, it in
            Unmanaged<Devices>.fromOpaque(ctx!).takeUnretainedValue().came(it)
        }, me, &iterators[0])
        IOServiceAddMatchingNotification(p, kIOTerminatedNotification, IOServiceMatching("IOHIDDevice"), { ctx, it in
            Unmanaged<Devices>.fromOpaque(ctx!).takeUnretainedValue().went(it)
        }, me, &iterators[1])
        // Reading each list once arms the notification and tells what is already there.
        came(iterators[0]); went(iterators[1])
        settled = true
    }
    private func came(_ it: io_iterator_t) {
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            func read(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(s, k as CFString, nil, 0)?.takeRetainedValue() }
            func number(_ k: String) -> Int { (read(k) as? NSNumber)?.intValue ?? 0 }
            let product = (read("Product") as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !product.isEmpty, let icon = Self.input(name: product, page: number("PrimaryUsagePage"), usage: number("PrimaryUsage"), transport: read("Transport") as? String ?? "", builtIn: (read("Built-In") as? NSNumber)?.boolValue ?? false) else { continue }
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(s, &id)
            let key = "\(number("VendorID")):\(number("ProductID")):\(read("SerialNumber") as? String ?? String(number("LocationID")))"
            services[id] = key
            guard inputs[key] == nil else { continue }
            let level = (IORegistryEntrySearchCFProperty(s, kIOServicePlane, "BatteryPercent" as CFString, nil, IOOptionBits(kIORegistryIterateRecursively)) as? NSNumber)?.intValue
            let n = News(icon: icon, name: product == "USB Receiver" ? L("USB alıcısı") : product, on: true, battery: level)
            inputs[key] = n
            if settled, Settings.shared.deviceNews { report(n) }
        }
    }
    private func went(_ it: io_iterator_t) {
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(s, &id)
            guard let key = services.removeValue(forKey: id), !services.values.contains(key), var n = inputs.removeValue(forKey: key) else { continue }
            n.on = false; n.battery = nil
            if settled, Settings.shared.deviceNews { report(n) }
        }
    }

    // MARK: Headphones and speakers

    private var sound: [AudioDeviceID: News] = [:]
    static func soundIcon(_ name: String, _ usual: String) -> String {
        let n = name.lowercased()
        return n.contains("airpods max") ? "airpodsmax" : n.contains("airpods pro") ? "airpodspro" : n.contains("airpods") ? "airpods" : n.contains("homepod") ? "homepod.fill" : usual
    }
    private func readSound() -> [AudioDeviceID: News] {
        // Screens announce themselves, and what is built in never leaves.
        Dictionary(uniqueKeysWithValues: SystemControls.shared.listOutputs().filter { ["headphones", "hifispeaker"].contains($0.icon) && $0.plugged }.map { ($0.id, News(icon: Self.soundIcon($0.name, $0.icon == "headphones" ? "headphones" : "hifispeaker.fill"), name: $0.name, on: true)) })
    }
    private func watchSound() {
        sound = readSound()
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [self] _, _ in
            let now = readSound(), old = sound
            sound = now
            guard Settings.shared.deviceNews else { return }
            for (id, n) in now where old[id] == nil { report(n) }
            for (id, n) in old where now[id] == nil { var n = n; n.on = false; report(n) }
        }
    }

    // MARK: Disks

    private var disks: [String: String] = [:]
    /// Installer images are not disks to the person who opened one.
    private static func real(_ u: URL) -> Bool {
        guard (try? u.resourceValues(forKeys: [.volumeIsBrowsableKey]))?.volumeIsBrowsable != false else { return false }
        guard let s = DASessionCreate(nil), let d = DADiskCreateFromVolumePath(nil, s, u as CFURL), let i = DADiskCopyDescription(d) as? [String: Any] else { return true }
        return i[kDADiskDescriptionDeviceModelKey as String] as? String != "Disk Image" && i[kDADiskDescriptionDeviceProtocolKey as String] as? String != "Virtual Interface"
    }
    private func watchDisks() {
        for u in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? [] where u.path != "/" && Self.real(u) { disks[u.path] = FileManager.default.displayName(atPath: u.path) }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [self] n in
            guard let u = n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL, Self.real(u) else { return }
            let name = n.userInfo?[NSWorkspace.localizedVolumeNameUserInfoKey] as? String ?? u.lastPathComponent
            disks[u.path] = name
            if Settings.shared.diskNews { report(News(icon: "externaldrive.fill", name: name, on: true, note: L("takıldı"))) }
        }
        ws.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [self] n in
            guard let u = n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL, let name = disks.removeValue(forKey: u.path) else { return }
            if Settings.shared.diskNews { report(News(icon: "externaldrive.fill", name: name, on: false, note: L("çıkarıldı"))) }
        }
    }

    // MARK: Internet

    private let path = NWPathMonitor()
    private var online: Bool?
    private var netCheck: DispatchWorkItem?
    private func watchInternet() {
        path.pathUpdateHandler = { [weak self] p in
            guard let self else { return }
            let now = p.status == .satisfied
            self.netCheck?.cancel()
            guard let was = self.online else { self.online = now; return }
            guard now != was else { return }
            // Switching networks drops the line for a moment. Only a real gap is told.
            let w = DispatchWorkItem { [weak self] in
                self?.online = now
                if Settings.shared.netNews { self?.report(News(icon: now ? "wifi" : "wifi.slash", name: L("İnternet"), on: now, note: now ? L("geri geldi") : L("bağlantısı kesildi"))) }
            }
            self.netCheck = w
            DispatchQueue.main.asyncAfter(deadline: .now() + (now ? 1 : 3), execute: w)
        }
        path.start(queue: .main)
    }
}
