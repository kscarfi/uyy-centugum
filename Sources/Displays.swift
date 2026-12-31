import AppKit
import IOKit

/// Brightness of every connected display.
///  - Mac and Apple displays: the same setting the brightness keys change.
///  - Other monitors: their own backlight, over the video cable (DDC/CI).
///  - Monitors that do not answer: the picture is dimmed instead.
final class Displays: ObservableObject {
    static let shared = Displays()
    enum Way: Equatable { case native, ddc(max: Int), software }
    struct Item: Identifiable, Equatable {
        let id: CGDirectDisplayID
        let name: String
        var way: Way
        var value: Double
    }
    @Published private(set) var items: [Item] = []

    private typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (UInt32, Float) -> Int32
    private typealias Can = @convention(c) (UInt32) -> Bool
    private static func sym<T>(_ n: String, _ t: T.Type) -> T? {
        dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        return dlsym(UnsafeMutableRawPointer(bitPattern: -2), n).map { unsafeBitCast($0, to: t) }
    }
    private let get = sym("DisplayServicesGetBrightness", Get.self)
    private let set = sym("DisplayServicesSetBrightness", Set.self)
    private let can = sym("DisplayServicesCanChangeBrightness", Can.self)

    private let queue = DispatchQueue(label: "centik.ddc", qos: .userInitiated) // monitors answer slowly
    private var services: [CGDirectDisplayID: DDC] = [:]    // only on queue
    private var wanted: [CGDirectDisplayID: Int] = [:]      // only on queue; newest value wins
    private var tables: [CGDirectDisplayID: [[CGGammaValue]]] = [:]
    private var touched: [CGDirectDisplayID: Date] = [:]

    private var asking: Swift.Set<CGDirectDisplayID> = []

    /// Changes one display by a step and returns the new value; nil while it is still being asked.
    func nudge(_ id: CGDirectDisplayID, _ d: Double) -> Double? {
        if !items.contains(where: { $0.id == id }) { scan() }
        refreshNative()
        guard !asking.contains(id), let i = items.first(where: { $0.id == id }) else { return nil }
        let v = min(1, max(0, i.value + d))
        set(id, v)
        return v
    }

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.services = [:] }
            self.tables = [:]
            if !self.items.isEmpty { self.items = []; self.scan() }
        }
    }

    private func native(_ id: CGDirectDisplayID) -> Double? {
        var b: Float = 0
        guard CGDisplayIsBuiltin(id) != 0 || can?(id) == true, get?(id, &b) == 0 else { return nil }
        return Double(b)
    }
    private func recentlyTouched(_ id: CGDirectDisplayID) -> Bool { touched[id].map { Date.now.timeIntervalSince($0) < 1.5 } ?? false }

    /// Cheap: only displays macOS controls itself.
    func refreshNative() {
        for i in items.indices where items[i].way == .native && !recentlyTouched(items[i].id) {
            if let v = native(items[i].id), abs(v - items[i].value) > 0.004 { items[i].value = v }
        }
    }

    /// Looks at every display. Called when the controls come on screen.
    func scan() {
        let screens = NSScreen.screens.compactMap { s in (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { ($0, CGDisplayIsBuiltin($0) != 0 ? L("Bu Mac") : s.localizedName) } }
        let old = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        items = screens.map { id, name in
            if let v = native(id) { return Item(id: id, name: name, way: .native, value: v) }
            return old[id] ?? Item(id: id, name: name, way: .software, value: 1)
        }
        let ask = items.filter { $0.way != .native && !($0.way == .software && $0.value < 1) }.map(\.id)
        guard !ask.isEmpty else { return }
        asking.formUnion(ask)
        queue.async { [self] in
            if ask.contains(where: { services[$0] == nil }) { DDC.find().forEach { services[$0] = $1 } }
            for id in ask {
                guard let r = services[id]?.read(), r.max > 0 else { DispatchQueue.main.async { self.asking.remove(id) }; continue }
                DispatchQueue.main.async {
                    self.asking.remove(id)
                    guard !self.recentlyTouched(id), let i = self.items.firstIndex(where: { $0.id == id }) else { return }
                    self.items[i].way = .ddc(max: r.max)
                    self.items[i].value = Double(r.now) / Double(r.max)
                }
            }
        }
    }

    func set(_ id: CGDirectDisplayID, _ v: Double) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        touched[id] = .now
        items[i].value = v
        switch items[i].way {
        case .native: _ = set?(id, Float(v))
        case .ddc(let max):
            let n = Int((v * Double(max)).rounded())
            queue.async { [self] in
                let idle = wanted[id] == nil
                wanted[id] = n
                guard idle else { return }
                // Let the slider get ahead; only its newest place is sent.
                queue.asyncAfter(deadline: .now() + 0.03) { [self] in
                    guard let n = wanted.removeValue(forKey: id) else { return }
                    services[id]?.write(n)
                }
            }
        case .software: dim(id, v)
        }
    }

    /// Scales the display's own colour table. macOS restores it when the app quits.
    private func dim(_ id: CGDirectDisplayID, _ v: Double) {
        if tables[id] == nil {
            var n: UInt32 = 0, r = [CGGammaValue](repeating: 0, count: 256), g = r, b = r
            guard CGGetDisplayTransferByTable(id, 256, &r, &g, &b, &n) == .success, n > 0 else { return }
            tables[id] = [r, g, b].map { Array($0.prefix(Int(n))) }
        }
        guard let t = tables[id] else { return }
        let k = Float(0.15 + 0.85 * v) // never fully black
        let s = t.map { $0.map { $0 * k } }
        CGSetDisplayTransferByTable(id, UInt32(s[0].count), s[0], s[1], s[2])
        if v >= 1 { tables[id] = nil }
    }

    #if DEV
    func sample(_ i: [Item]) { items = i }
    static func peak(_ id: CGDirectDisplayID) -> Float { var n: UInt32 = 0, r = [CGGammaValue](repeating: 0, count: 256), g = r, b = r; CGGetDisplayTransferByTable(id, 256, &r, &g, &b, &n); return r[max(0, Int(n) - 1)] }
    #endif
}

/// Talks to one monitor over DDC/CI: feature 0x10 is brightness.
final class DDC {
    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private static func sym<T>(_ n: String, _ t: T.Type) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), n).map { unsafeBitCast($0, to: t) } }
    private static let create = sym("IOAVServiceCreateWithService", Create.self)
    private static let readI2C = sym("IOAVServiceReadI2C", Transfer.self)
    private static let writeI2C = sym("IOAVServiceWriteI2C", Transfer.self)

    private let service: CFTypeRef
    private init(_ s: CFTypeRef) { service = s }

    /// Pairs each external display with its cable by its place in the device tree,
    /// so two monitors of the same model are never mixed up.
    static func find() -> [CGDirectDisplayID: DDC] {
        typealias Info = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
        dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_NOW)
        guard let create, let info = sym("CoreDisplay_DisplayCreateInfoDictionary", Info.self) else { return [:] }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        var place: [String: CGDirectDisplayID] = [:]
        for id in ids.prefix(Int(n)) where CGDisplayIsBuiltin(id) == 0 {
            if let d = info(id)?.takeRetainedValue() as? [String: Any], let l = d["IODisplayLocation"] as? String { place[l] = id }
        }
        guard !place.isEmpty else { return [:] }
        var it: io_iterator_t = 0, found: [CGDirectDisplayID: DDC] = [:], current: CGDirectDisplayID?
        IORegistryEntryCreateIterator(IORegistryGetRootEntry(kIOMainPortDefault), kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &it)
        defer { IOObjectRelease(it) }
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            var raw = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(s, &raw)
            switch String(cString: raw) {
            case "AppleCLCD2", "IOMobileFramebufferShim":
                var p = [CChar](repeating: 0, count: 512)
                IORegistryEntryGetPath(s, kIOServicePlane, &p)
                current = place[String(cString: p)]
            case "DCPAVServiceProxy":
                let l = IORegistryEntryCreateCFProperty(s, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String
                if let id = current, l == "External", let av = create(nil, s)?.takeRetainedValue() { found[id] = DDC(av); current = nil }
            default: break
            }
        }
        return found
    }

    static func packet(_ body: [UInt8]) -> [UInt8] { body + [body.reduce(0x6E ^ 0x51, ^)] }
    static func parse(_ r: [UInt8]) -> (now: Int, max: Int)? {
        guard r.count == 11, r[2] == 0x02, r[3] == 0, r[4] == 0x10, r.dropLast().reduce(0x50, ^) == r[10] else { return nil }
        return (Int(r[8]) << 8 | Int(r[9]), Int(r[6]) << 8 | Int(r[7]))
    }

    func read() -> (now: Int, max: Int)? {
        for _ in 0..<4 {
            var q = Self.packet([0x82, 0x01, 0x10])
            guard Self.writeI2C?(service, 0x37, 0x51, &q, UInt32(q.count)) == 0 else { usleep(30_000); continue }
            usleep(50_000)
            var r = [UInt8](repeating: 0, count: 11)
            if Self.readI2C?(service, 0x37, 0x51, &r, 11) == 0, let v = Self.parse(r) { return v }
            usleep(40_000)
        }
        return nil
    }
    func write(_ v: Int) {
        var q = Self.packet([0x84, 0x03, 0x10, UInt8(v >> 8 & 255), UInt8(v & 255)])
        for _ in 0..<2 { _ = Self.writeI2C?(service, 0x37, 0x51, &q, UInt32(q.count)); usleep(15_000) } // some monitors miss the first
        usleep(20_000)
    }
}
