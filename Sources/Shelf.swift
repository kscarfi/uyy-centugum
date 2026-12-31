import AppKit
import QuickLookThumbnailing
import SwiftUI

/// A place to park files while moving between windows. It only points at the
/// originals: nothing is copied, moved or deleted.
final class Shelf: ObservableObject {
    static let shared = Shelf()
    @Published private(set) var files: [URL]
    @Published private(set) var thumbs: [URL: NSImage] = [:]

    private init() {
        files = (UserDefaults.standard.stringArray(forKey: "shelf") ?? []).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
    private func save() { UserDefaults.standard.set(files.map(\.path), forKey: "shelf") }

    func add(_ urls: [URL]) {
        let new = urls.filter { $0.isFileURL && !files.contains($0) }
        guard !new.isEmpty else { return }
        files.insert(contentsOf: new, at: 0)
        save()
    }
    /// Screenshots add themselves, so only the last ten stay.
    func addShot(_ u: URL, _ ready: @escaping (NSImage?) -> Void) {
        add([u])
        let d = UserDefaults.standard
        let mine = [u.path] + (d.stringArray(forKey: "shelfShots") ?? []).filter { $0 != u.path }
        d.set(Array(mine.prefix(10)), forKey: "shelfShots")
        let old = Set(mine.dropFirst(10))
        if files.contains(where: { old.contains($0.path) }) { files.removeAll { old.contains($0.path) }; save() }
        loadThumb(u, then: ready)
    }
    func remove(_ u: URL) { offerUndo(L("Raftan kaldırıldı")); files.removeAll { $0 == u }; thumbs[u] = nil; save() }
    func clear() { offerUndo(L("Raf boşaltıldı")); files = []; thumbs = [:]; save() }
    private func offerUndo(_ text: String) {
        let old = files
        UndoOffer.shared.offer(text) { [weak self] in self?.files = old; self?.save() }
    }
    func prune() {
        let live = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        if live != files { files = live; save() }
    }
    func airDrop(_ urls: [URL]) { NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls) }

    func loadThumb(_ u: URL, then: @escaping (NSImage?) -> Void = { _ in }) {
        if let t = thumbs[u] { then(t); return }
        let r = QLThumbnailGenerator.Request(fileAt: u, size: CGSize(width: 96, height: 72), scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: r) { [weak self] t, _ in
            let i = t?.nsImage
            DispatchQueue.main.async { if let i { self?.thumbs[u] = i }; then(i) }
        }
    }
}

/// "Removed · Undo", for a few seconds. Also answers to ⌘Z.
final class UndoOffer: ObservableObject {
    static let shared = UndoOffer()
    struct Offer: Identifiable { let id = UUID(); let text: String; let undo: () -> Void }
    @Published private(set) var current: Offer?
    func offer(_ text: String, _ undo: @escaping () -> Void) {
        let o = Offer(text: text, undo: undo)
        current = o
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in if self?.current?.id == o.id { self?.current = nil } }
    }
    func perform() { let c = current; current = nil; c?.undo() }
}

/// Files in the drag that is happening now.
enum DragFiles {
    static var current: () -> [URL] = {
        NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    /// A web link, such as a tab or address dragged out of the browser.
    static var link: Pin? {
        let pb = NSPasteboard(name: .drag)
        guard current().isEmpty, let u = pb.string(forType: .URL) ?? NSURL(from: pb)?.absoluteString else { return nil }
        return Pin.tab(u, title: pb.string(forType: .init("public.url-name")))
    }
    /// Apps and links go to the strip, any other file to the shelf.
    @discardableResult static func drop(at index: Int?) -> Bool {
        let f = current(), s = Settings.shared
        let done: String
        if forStrip {
            if let l = link { s.add([l], at: index) } else { s.addApps(f, at: index) }
            done = L("Şeride eklendi")
        } else if forShelf {
            Shelf.shared.add(f)
            if Notches.shared.current != nil { s.lastTab = .shelf } // show where it went
            done = L("Rafa eklendi")
        } else { return false }
        Haptic.tap()
        if Notches.shared.current == nil { Activities.shared.show(.message(icon: "checkmark.circle.fill", text: done), for: 2) }
        return true
    }
    /// Only places the user can see take a drop.
    static var forStrip: Bool { Settings.shared.showDock && (onlyApps || link != nil) }
    static var forShelf: Bool { !onlyApps && !current().isEmpty && Settings.shared.visibleTabs.contains(.shelf) }
    static var onlyApps: Bool { let f = current(); return !f.isEmpty && f.allSatisfy { $0.pathExtension == "app" } }
}
