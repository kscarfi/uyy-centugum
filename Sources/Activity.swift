import AppKit
import SwiftUI

/// Short-lived news the closed notch shows by itself.
enum Activity: Equatable {
    case power(level: Int, charging: Bool)
    case track(title: String, artist: String)
    case message(icon: String, text: String)
    case timerDone
    case level(icon: String, value: Double)
    case shot(NSImage?)
    case device(Devices.News)

    /// Extra height below the notch.
    var drop: CGFloat {
        switch self {
        case .power: 0
        case .message, .shot, .device: 30
        case .level: 24
        case .track: 34
        case .timerDone: 44
        }
    }
}

final class Activities: ObservableObject {
    static let shared = Activities()
    @Published private(set) var current: Activity?
    /// Where opening the notch should lead while this news is up.
    private(set) var tab: Tab?
    private var end: DispatchWorkItem?
    /// Devices that came together take turns, and wait for whatever is being shown.
    private var line: [(Activity, Double)] = []

    func show(_ a: Activity, for seconds: Double, tab t: Tab? = nil) {
        var always = a == .timerDone
        if case .level = a { always = true }
        guard Settings.shared.showWings || always else { return }
        if case .device = a, current != nil { if line.count < 4 { line.append((a, seconds)) }; return }
        if current == .timerDone, a != .timerDone { return }
        end?.cancel()
        current = a; tab = t
        let item = DispatchWorkItem { [weak self] in self?.next() }
        end = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }
    private func next() {
        current = nil; tab = nil
        if !line.isEmpty { let (a, s) = line.removeFirst(); show(a, for: s) }
    }
    func clear() { end?.cancel(); current = nil; tab = nil; line = [] }
}

/// A countdown. One wake-up at the end; the display counts by itself.
final class Countdown: ObservableObject {
    static let shared = Countdown()
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var end: Date?
    @Published private(set) var remaining: TimeInterval? // while paused
    private var fire: Timer?

    var active: Bool { end != nil || remaining != nil }
    var running: Bool { end != nil }

    func start(_ seconds: TimeInterval) { total = seconds; run(seconds) }
    private func run(_ seconds: TimeInterval) {
        remaining = nil
        end = .now + seconds
        fire?.invalidate()
        fire = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in self?.finish() }
        RunLoop.main.add(fire!, forMode: .common)
    }
    func pause() { guard let e = end else { return }; remaining = max(0, e.timeIntervalSinceNow); end = nil; fire?.invalidate() }
    func resume() { if let r = remaining { run(r) } }
    func cancel() { fire?.invalidate(); end = nil; remaining = nil }
    func add(_ s: TimeInterval) {
        total += s
        if let r = remaining { remaining = r + s } else if let e = end { run(max(1, e.timeIntervalSinceNow + s)) }
    }
    private func finish() {
        cancel()
        NSSound(named: "Glass")?.play()
        Activities.shared.show(.timerDone, for: 20)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: L("Süre doldu"), .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    func fraction(at d: Date) -> Double {
        let left = remaining ?? end?.timeIntervalSince(d) ?? 0
        return total > 0 ? min(1, max(0, left / total)) : 0
    }
    func left(at d: Date) -> TimeInterval { max(0, remaining ?? end?.timeIntervalSince(d) ?? 0) }
}

func clock(_ s: Double) -> String {
    let n = Int(max(0, s)), h = n / 3600
    return h > 0 ? String(format: "%d:%02d:%02d", h, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
}
