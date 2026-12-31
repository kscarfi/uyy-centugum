import AppKit
import EventKit
import SwiftUI

/// Today's calendar. Asks for access only when the user presses the button.
final class Agenda: ObservableObject {
    static let shared = Agenda()
    struct Item: Identifiable, Equatable {
        let id: String, title: String, start: Date, end: Date, allDay: Bool, color: Color, join: URL?
    }
    enum Access { case unknown, denied, granted }

    @Published private(set) var items: [Item] = []
    @Published private(set) var access = Access.unknown
    private lazy var store = EKEventStore()
    private var watching = false

    var next: Item? { items.first { !$0.allDay && $0.end > .now } }
    var upcoming: [Item] { items.filter { !$0.allDay && $0.end > .now } + items.filter(\.allDay) }
    var finished: Int { items.count { !$0.allDay && $0.end <= .now } }
    /// The event to mention in the header: starting within the hour, or going on.
    var soon: Item? { next.flatMap { $0.start.timeIntervalSinceNow < 3600 ? $0 : nil } }

    func refresh() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .unknown; return
        default: access = .denied; return
        }
        if !watching {
            watching = true
            NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.refresh() }
        }
        let store = store
        DispatchQueue.global(qos: .userInitiated).async {
            let day = Calendar.current.startOfDay(for: .now)
            let found = store.events(matching: store.predicateForEvents(withStart: day, end: day + 86400, calendars: nil))
                .filter { $0.status != .canceled }
                .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
                .map { e in
                    Item(id: "\(e.eventIdentifier ?? "")\(e.startDate.timeIntervalSince1970)", title: e.title ?? L("Adsız"), start: e.startDate, end: e.endDate,
                         allDay: e.isAllDay, color: Color(nsColor: e.calendar.color), join: Self.meeting([e.url?.absoluteString, e.location, e.notes]))
                }
            DispatchQueue.main.async { if self.items != found { self.items = found }; Meetings.shared.plan() }
        }
    }

    func connect() {
        if access == .denied { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!); return }
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToEvents { [weak self] _, _ in DispatchQueue.main.async { self?.store.reset(); self?.refresh() } }
    }

    /// Finds a video call link of the well-known services.
    static func meeting(_ texts: [String?]) -> URL? {
        for t in texts.compactMap({ $0 }) {
            if let m = t.firstMatch(of: /https:\/\/(?:[a-z0-9-]+\.)*(?:zoom\.us\/(?:j|my|w)\/|meet\.google\.com\/|teams\.microsoft\.com\/|teams\.live\.com\/|webex\.com\/|facetime\.apple\.com\/)[^\s<>"')]+/.ignoresCase()) {
                return URL(string: String(m.0))
            }
        }
        return nil
    }

    #if DEV
    func sample(_ a: Access, _ i: [Item]) { access = a; items = i }
    #endif
}
