import AppKit
import AudioToolbox
import CoreAudio
import CoreBluetooth
import CoreWLAN
import IOKit.ps
import IOKit.pwr_mgt

private func symbol<T>(_ path: String, _ name: String, _ type: T.Type) -> T? {
    guard let h = dlopen(path, RTLD_NOW), let s = dlsym(h, name) else { return nil }
    return unsafeBitCast(s, to: type)
}

/// Mac controls: sound, brightness and the toggles. Read while the panel is open.
final class SystemControls: ObservableObject {
    static let shared = SystemControls()

    struct Output: Identifiable, Equatable { let id: AudioDeviceID; let name: String; let icon: String; var plugged = false }

    @Published var volume: Float = 0
    @Published var muted = false
    @Published var canSetVolume = true
    @Published var outputs: [Output] = []
    @Published var outputID: AudioDeviceID = 0
    @Published var wifi: Bool?
    @Published var bluetooth: Bool?
    @Published var bluetoothAllowed = false
    @Published var dark = false
    @Published var nightShift: Bool?
    @Published var awake = false
    @Published var micMuted: Bool?
    @Published var battery: (level: Int, charging: Bool)?

    private var assertion: IOPMAssertionID = 0
    private var savedMicVolume: Float = 0.7
    private var holdUntil = Date.distantPast // don't let a refresh fight a slider being dragged

    private static let pf = "/System/Library/PrivateFrameworks/"
    private let getTheme = symbol(pf + "SkyLight.framework/SkyLight", "SLSGetAppearanceThemeLegacy", (@convention(c) () -> Bool).self)
    private let setTheme = symbol(pf + "SkyLight.framework/SkyLight", "SLSSetAppearanceThemeLegacy", (@convention(c) (Bool) -> Void).self)
    private let getBT = symbol("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", "IOBluetoothPreferenceGetControllerPowerState", (@convention(c) () -> Int32).self)
    private let setBT = symbol("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", "IOBluetoothPreferenceSetControllerPowerState", (@convention(c) (Int32) -> Void).self)
    private let lockNow = symbol(pf + "login.framework/login", "SACLockScreenImmediate", (@convention(c) () -> Int32).self)
    private lazy var nightClient: NSObject? = {
        dlopen(Self.pf + "CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        return (NSClassFromString("CBBlueLightClient") as? NSObject.Type)?.init()
    }()

    func refresh() {
        battery = readBattery()
        if Date.now > holdUntil {
            outputID = device(kAudioHardwarePropertyDefaultOutputDevice)
            outputs = listOutputs()
            let v = readVolume(outputID, kAudioDevicePropertyScopeOutput)
            canSetVolume = v != nil
            volume = v ?? 0
            muted = readMute(outputID, kAudioDevicePropertyScopeOutput) ?? false
        }
        Displays.shared.refreshNative()
        wifi = CWWiFiClient.shared().interface()?.powerOn()
        // Reading Bluetooth makes macOS ask for permission, so wait until the user taps the tile.
        bluetoothAllowed = CBManager.authorization == .allowedAlways
        bluetooth = getBT.map { bluetoothAllowed && $0() != 0 }
        dark = getTheme?() ?? false
        nightShift = readNightShift()
        let mic = device(kAudioHardwarePropertyDefaultInputDevice)
        micMuted = mic == 0 ? nil : readMute(mic, kAudioDevicePropertyScopeInput) ?? readVolume(mic, kAudioDevicePropertyScopeInput).map { $0 == 0 }
    }

    // MARK: Sound

    private func address(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        .init(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private func device(_ sel: AudioObjectPropertySelector) -> AudioDeviceID {
        var a = address(sel), id: AudioDeviceID = 0, size = UInt32(4)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }
    private func readVolume(_ id: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Float? {
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope), v: Float = 0, size = UInt32(4)
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(id, &a), AudioObjectIsPropertySettable(id, &a, &settable) == 0, settable.boolValue,
              AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == 0 else { return nil }
        return v
    }
    private func writeVolume(_ id: AudioDeviceID, _ scope: AudioObjectPropertyScope, _ value: Float) {
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope), v = value
        AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v)
    }
    private func readMute(_ id: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Bool? {
        var a = address(kAudioDevicePropertyMute, scope), v: UInt32 = 0, size = UInt32(4)
        guard AudioObjectHasProperty(id, &a), AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == 0 else { return nil }
        return v != 0
    }
    @discardableResult
    private func writeMute(_ id: AudioDeviceID, _ scope: AudioObjectPropertyScope, _ on: Bool) -> Bool {
        var a = address(kAudioDevicePropertyMute, scope), v: UInt32 = on ? 1 : 0
        return AudioObjectHasProperty(id, &a) && AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v) == 0
    }
    func listOutputs() -> [Output] {
        var a = address(kAudioHardwarePropertyDevices), size = UInt32(0)
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / 4)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == 0 else { return [] }
        return ids.compactMap { id in
            var s = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput), n = UInt32(0)
            guard AudioObjectGetPropertyDataSize(id, &s, 0, nil, &n) == 0, n > 0 else { return nil }
            var na = address(kAudioObjectPropertyName), name: Unmanaged<CFString>?, ns = UInt32(MemoryLayout<CFString?>.size)
            guard AudioObjectGetPropertyData(id, &na, 0, nil, &ns, &name) == 0, let cf = name?.takeRetainedValue() else { return nil }
            var ta = address(kAudioDevicePropertyTransportType), t: UInt32 = 0, ts = UInt32(4)
            AudioObjectGetPropertyData(id, &ta, 0, nil, &ts, &t)
            let icon = switch t {
            case kAudioDeviceTransportTypeBuiltIn: "laptopcomputer"
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "headphones"
            case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "display"
            case kAudioDeviceTransportTypeAirPlay: "airplayaudio"
            default: "hifispeaker"
            }
            return Output(id: id, name: cf as String, icon: icon, plugged: [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeUSB].contains(t))
        }
    }

    func setVolume(_ v: Float) {
        holdUntil = .now + 0.8
        volume = v
        writeVolume(outputID, kAudioDevicePropertyScopeOutput, v)
        if muted && v > 0 { muted = false; writeMute(outputID, kAudioDevicePropertyScopeOutput, false) }
    }
    func toggleMute() { muted.toggle(); writeMute(outputID, kAudioDevicePropertyScopeOutput, muted) }
    func selectOutput(_ id: AudioDeviceID) {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice), v = id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, 4, &v)
        holdUntil = .distantPast
        refresh()
    }
    func toggleMic() {
        let mic = device(kAudioHardwarePropertyDefaultInputDevice), on = !(micMuted ?? false)
        if !writeMute(mic, kAudioDevicePropertyScopeInput, on) {
            if on { savedMicVolume = max(0.1, readVolume(mic, kAudioDevicePropertyScopeInput) ?? 0.7) }
            writeVolume(mic, kAudioDevicePropertyScopeInput, on ? 0 : savedMicVolume)
        }
        refresh()
    }

    // MARK: Display

    func toggleDark() { dark.toggle(); setTheme?(dark) }

    private func readNightShift() -> Bool? {
        guard let c = nightClient else { return nil }
        let sel = NSSelectorFromString("getBlueLightStatus:")
        guard c.responds(to: sel), let imp = c.method(for: sel) else { return nil }
        var status = [UInt8](repeating: 0, count: 128) // struct: active, enabled, …
        let ok = status.withUnsafeMutableBytes {
            unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool).self)(c, sel, $0.baseAddress!)
        }
        return ok ? status[1] != 0 : nil
    }
    func toggleNightShift() {
        guard let c = nightClient, let now = nightShift else { return }
        let sel = NSSelectorFromString("setEnabled:")
        guard c.responds(to: sel), let imp = c.method(for: sel) else { return }
        _ = unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, Bool) -> Bool).self)(c, sel, !now)
        nightShift = !now
    }

    // MARK: Toggles and actions

    func toggleWifi() {
        let on = !(wifi ?? false)
        wifi = on
        DispatchQueue.global().async { try? CWWiFiClient.shared().interface()?.setPower(on) }
    }
    func toggleBluetooth() {
        guard bluetoothAllowed else {
            if CBManager.authorization == .notDetermined { DispatchQueue.global().async { _ = self.getBT?() } }
            else { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!) }
            return
        }
        let on = !(bluetooth ?? false); bluetooth = on; setBT?(on ? 1 : 0)
    }
    func toggleAwake() {
        if awake { IOPMAssertionRelease(assertion); awake = false; return }
        awake = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                            "Uyy Çentuğum!" as CFString, &assertion) == kIOReturnSuccess
    }
    func screenshot() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"), configuration: .init())
    }
    func pickColor() {
        NSColorSampler().show { c in
            guard let c = c?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            Activities.shared.show(.message(icon: "eyedropper", text: L("\(hex) kopyalandı")), for: 2.5)
        }
    }

    /// macOS calls this when power changes, so nothing has to poll for it.
    func watchPower() {
        battery = readBattery()
        let src = IOPSNotificationCreateRunLoopSource({ _ in
            let s = SystemControls.shared, old = s.battery
            s.battery = s.readBattery()
            guard let now = s.battery, let old else { return }
            if now.charging != old.charging { Activities.shared.show(.power(level: now.level, charging: now.charging), for: 3) }
            else if !now.charging, now.level <= 20, old.level > 20 { Activities.shared.show(.power(level: now.level, charging: false), for: 5) }
        }, nil)?.takeRetainedValue()
        if let src { CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode) }
    }

    func lock() { _ = lockNow?() }
    func sleepDisplay() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["displaysleepnow"]
        try? p.run()
    }

    private func readBattery() -> (Int, Bool)? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for s in list {
            guard let d = IOPSGetPowerSourceDescription(blob, s)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let c = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            return (c, d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }
}
