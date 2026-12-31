import AppKit

/// Copy several things, then paste them in the same order with plain ⌘V.
/// The clipboard always holds the one whose turn it is.
final class PasteQueue: ObservableObject {
    static let shared = PasteQueue()
    @Published private(set) var active = false
    @Published private(set) var items: [Clip] = []
    private var monitor: Any?
    private var pending = 0
    private var board = Clipboard.shared

    func toggle() {
        if active { stop(); Activities.shared.show(.message(icon: "list.number", text: L("Sıralı yapıştırma kapandı")), for: 1.6); return }
        guard Access.trusted() else { Access.ask(L("Sıralı yapıştırma")); return }
        start()
        Activities.shared.show(.message(icon: "list.number", text: L("Sırayla kopyala, sonra ⌘V ile yapıştır")), for: 3)
    }
    func start(_ b: Clipboard = .shared) {
        active = true; items = []; pending = 0; board = b
        board.watch(fast: true)
        // Only while this mode is on. It looks for ⌘V and nothing else.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if !e.isARepeat, e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command, e.charactersIgnoringModifiers?.lowercased() == "v" { self?.pasted() }
        }
    }
    func stop() {
        guard active else { return }
        active = false; items = []
        board.watch(fast: false)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
    #if DEV
    func sample(_ n: Int?) { active = n != nil; items = (0..<(n ?? 0)).map { Clip(kind: .text, text: "\($0)", hash: "\($0)") } }
    #endif
    func add(_ c: Clip, to b: Clipboard) {
        guard b === board else { return }
        items.append(c)
        if items.count > 1 { board.write(items[0]) }
    }
    /// The app reads the clipboard just after ⌘V, so the next one waits a moment.
    func pasted() {
        guard active, !items.isEmpty else { return }
        pending += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            guard active, pending > 0, !items.isEmpty else { return }
            pending -= 1
            items.removeFirst()
            if let n = items.first { board.write(n) }
            else { stop(); Activities.shared.show(.message(icon: "checkmark.circle.fill", text: L("Hepsi yapıştırıldı")), for: 1.6) }
        }
    }
}
