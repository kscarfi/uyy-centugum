import AppKit
import CryptoKit
import ImageIO
import Vision

struct Clip: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case text, link, color, image, files }
    var id = UUID()
    var kind: Kind
    var text = ""
    var rtf: Data?
    var html: Data?
    var imageFile: String?
    var pixels: String?
    var paths: [String] = []
    var source: String?
    var date = Date()
    var pinned = false
    var hash: String

    var label: String {
        switch kind {
        case .image: L("Görsel") + (pixels.map { ", \($0)" } ?? "")
        case .files: paths.count == 1 ? (paths[0] as NSString).lastPathComponent : L("\(paths.count) dosya")
        default: text
        }
    }
}

/// Clipboard history. Skips anything apps mark as secret or temporary.
final class Clipboard: ObservableObject {
    static let shared = Clipboard()
    @Published private(set) var items: [Clip] = []
    @Published var query = "" { didSet { if selection != nil || !query.isEmpty { selection = 0 } } }
    /// What the history is narrowed to, like the tokens in Finder's search field.
    enum Filter: Hashable {
        case kind(Clip.Kind), app(String)
        var title: String {
            switch self {
            case .kind(let k): switch k { case .text: L("Metinler"); case .link: L("Bağlantılar"); case .color: L("Renkler"); case .image: L("Görseller"); case .files: L("Dosyalar") }
            case .app(let id): NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { Dock.fileName($0.path) } ?? id
            }
        }
        var icon: String {
            switch self {
            case .kind(let k): switch k { case .text: "text.alignleft"; case .link: "link"; case .color: "paintpalette"; case .image: "photo"; case .files: "doc" }
            case .app: "app"
            }
        }
        /// Copied pictures and picture files are the same thing to the user.
        func takes(_ c: Clip) -> Bool {
            switch self {
            case .kind(.image): c.kind == .image || c.kind == .files && c.paths.contains { ["png", "jpg", "jpeg", "gif", "heic", "webp", "tiff"].contains(($0 as NSString).pathExtension.lowercased()) }
            case .kind(let k): c.kind == k
            case .app(let id): c.source == id
            }
        }
    }
    @Published var filter: Filter? { didSet { if filter != oldValue { if selection != nil { selection = 0 } } } }
    /// Apps something was copied from, the busiest first.
    var sources: [String] {
        let n = Dictionary(grouping: items.compactMap(\.source), by: { $0 }).mapValues(\.count)
        return n.keys.sorted { (n[$0]!, $1) > (n[$1]!, $0) }.prefix(8).map { $0 }
    }
    @Published var selection: Int?       // card picked with the arrow keys
    @Published var focus = 0             // goes up when the user starts typing
    @Published var submit = 0            // goes up when Return is pressed
    @Published private(set) var deleted: (clip: Clip, index: Int)?
    var selected: Clip? { selection.flatMap { filtered.indices.contains($0) ? filtered[$0] : nil } }
    func select(_ i: Int) { let n = filtered.count; selection = n == 0 ? nil : min(max(0, i), n - 1) }

    private let pb: NSPasteboard
    private var count = -1
    private var timer: Timer?
    private let thumbs = NSCache<NSString, NSImage>()
    private let io = DispatchQueue(label: "centik.clipboard")
    fileprivate let dir: URL
    private var index: URL { dir.appendingPathComponent("history.json") }

    init(pasteboard: NSPasteboard = .general, folder: URL = AppPaths.support.appendingPathComponent("Pano")) {
        pb = pasteboard
        dir = folder
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        thumbs.countLimit = 120
        if Settings.shared.clipPersist, let d = try? Data(contentsOf: index), let saved = try? JSONDecoder().decode([Clip].self, from: d) {
            items = saved
        }
    }

    var filtered: [Clip] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let items = filter.map { f in self.items.filter(f.takes) } ?? self.items
        let hits = q.isEmpty ? items : items.filter { $0.label.localizedStandardContains(q) || $0.paths.contains { $0.localizedStandardContains(q) } }
        return hits.filter(\.pinned) + hits.filter { !$0.pinned }
    }

    func start() {
        count = pb.changeCount - (items.isEmpty ? 1 : 0)
        watch(fast: false)
    }
    func watch(fast: Bool) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: fast ? 0.15 : 0.6, repeats: true) { [weak self] _ in self?.check() }
        timer?.tolerance = fast ? 0.05 : 0.3
    }
    /// Seconds since something new was copied.
    var age: Double { items.first.map { Date.now.timeIntervalSince($0.date) } ?? .infinity }

    func check() {
        guard pb.changeCount != count else { return }
        count = pb.changeCount
        guard !Settings.shared.clipPaused || PasteQueue.shared.active else { return }
        capture()
    }

    private func capture() {
        let types = Set((pb.types ?? []).map(\.rawValue))
        let secret = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
                      "com.agilebits.onepassword", "de.petermaurer.TransientPasteboardType"]
        guard types.isDisjoint(with: secret) else { return }
        let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            let paths = urls.map(\.path)
            add(Clip(kind: .files, paths: paths, source: source, hash: digest(Data(paths.joined(separator: "\n").utf8))))
            return
        }
        let string = pb.string(forType: .string) ?? ""
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let original = pb.data(forType: .png)
            guard let data = original ?? pb.data(forType: .tiff), data.count < 60_000_000 else { return }
            io.async { [self] in
                // A PNG is kept exactly as it came; anything else is converted once.
                guard let rep = NSBitmapImageRep(data: data), let png = original ?? rep.representation(using: .png, properties: [:]) else { return }
                let hash = digest(png), name = "\(hash.prefix(24)).png"
                try? png.write(to: dir.appendingPathComponent(name), options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dir.appendingPathComponent(name).path)
                let clip = Clip(kind: .image, imageFile: name, pixels: "\(rep.pixelsWide) × \(rep.pixelsHigh)", source: source, hash: hash)
                DispatchQueue.main.async { self.add(clip) }
            }
            return
        }
        guard string.utf8.count < 2_000_000 else { return }
        var kind = Clip.Kind.text
        if trimmed.range(of: "^#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})$", options: .regularExpression) != nil { kind = .color }
        else if !trimmed.contains(where: \.isWhitespace), let u = URL(string: trimmed), ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") { kind = .link }
        func small(_ t: NSPasteboard.PasteboardType) -> Data? { pb.data(forType: t).flatMap { $0.count < 200_000 ? $0 : nil } }
        add(Clip(kind: kind, text: string, rtf: small(.rtf), html: small(.html), source: source, hash: digest(Data(string.utf8))))
    }

    private func digest(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    private func add(_ new: Clip) {
        var clip = new
        if let i = items.firstIndex(where: { $0.hash == clip.hash }) { clip.pinned = items[i].pinned; clip.id = items[i].id; items.remove(at: i) }
        items.insert(clip, at: 0)
        trim()
        if PasteQueue.shared.active { PasteQueue.shared.add(clip, to: self) }
    }

    func trim() {
        var kept = 0
        items = items.filter { c in
            if c.pinned { return true }
            kept += 1
            return kept <= Settings.shared.clipLimit
        }
        save()
    }

    func save() {
        let snapshot = items, undoable = deleted?.clip.imageFile, persist = Settings.shared.clipPersist
        io.async { [self] in
            let fm = FileManager.default
            if persist, let d = try? JSONEncoder().encode(snapshot) {
                try? d.write(to: index, options: .atomic)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: index.path)
            } else { try? fm.removeItem(at: index) }
            let used = Set(snapshot.compactMap(\.imageFile) + [undoable].compactMap { $0 })
            for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasSuffix(".png") && !used.contains(f) {
                try? fm.removeItem(at: dir.appendingPathComponent(f))
            }
        }
    }

    func copy(_ c: Clip, plain: Bool = false) {
        write(c, plain: plain)
        if let i = items.firstIndex(where: { $0.id == c.id }) { var m = items.remove(at: i); m.date = .now; items.insert(m, at: 0); save() }
    }

    /// Text of our own, kept out of the history.
    func write(_ text: String) { pb.clearContents(); pb.setString(text, forType: .string); count = pb.changeCount }
    /// Runs something that uses the clipboard, then puts back what was there.
    func ignoreCurrent() { count = pb.changeCount }

    /// Hands something to the user's app: pastes it if they chose that, otherwise leaves it copied.
    func deliver(_ c: Clip, _ model: NotchModel, paste: Bool = false) { copy(c); hand(model, paste: paste) }
    func deliver(_ text: String, _ model: NotchModel, paste: Bool = false) { write(text); hand(model, paste: paste) }
    private func hand(_ model: NotchModel, paste: Bool = false) {
        model.adding = nil
        if (paste || Settings.shared.autoPaste) && Access.trusted() {
            model.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { Self.paste() }
        } else {
            model.dismiss()
            if !model.open { Activities.shared.show(.message(icon: "checkmark.circle.fill", text: L("Kopyalandı")), for: 1.2) }
        }
    }

    /// Puts it on the clipboard without touching the history.
    func write(_ c: Clip, plain: Bool = false) {
        pb.clearContents()
        switch c.kind {
        case .files: pb.writeObjects(c.paths.map { URL(fileURLWithPath: $0) as NSURL })
        case .image:
            if let u = imageURL(c), let d = try? Data(contentsOf: u) {
                // Only the PNG, as macOS does for screenshots. A second TIFF copy was
                // huge, and apps that prefer TIFF could show it wrongly.
                pb.setData(d, forType: .png)
            }
        default:
            let item = NSPasteboardItem()
            item.setString(c.text, forType: .string)
            if !plain {
                if let r = c.rtf { item.setData(r, forType: .rtf) }
                if let h = c.html { item.setData(h, forType: .html) }
            }
            pb.writeObjects([item])
        }
        count = pb.changeCount
    }

    func togglePin(_ c: Clip) { if let i = items.firstIndex(where: { $0.id == c.id }) { items[i].pinned.toggle(); save() } }
    func delete(_ c: Clip) {
        guard let i = items.firstIndex(where: { $0.id == c.id }) else { return }
        items.remove(at: i)
        deleted = (c, i)
        save()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            if self?.deleted?.clip.id == c.id { self?.deleted = nil; self?.save() }
        }
    }
    func undoDelete() {
        guard let d = deleted else { return }
        items.insert(d.clip, at: min(d.index, items.count))
        deleted = nil
        save()
    }
    func clearUnpinned() { items.removeAll { !$0.pinned }; save() }

    func imageURL(_ c: Clip) -> URL? {
        if let f = c.imageFile { return dir.appendingPathComponent(f) }
        guard c.kind == .files, c.paths.count == 1 else { return nil }
        let ext = (c.paths[0] as NSString).pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "gif", "heic", "webp", "tiff"].contains(ext) ? URL(fileURLWithPath: c.paths[0]) : nil
    }

    func thumbnail(_ c: Clip) -> NSImage? {
        if let hit = thumbs.object(forKey: c.hash as NSString) { return hit }
        guard let u = imageURL(c), let src = CGImageSourceCreateWithURL(u as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                   kCGImageSourceCreateThumbnailWithTransform: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: 400] as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: .zero)
        thumbs.setObject(img, forKey: c.hash as NSString)
        return img
    }

    /// Reads the text in an image, on this Mac, and copies it.
    func copyText(in c: Clip) {
        guard let u = imageURL(c) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let r = VNRecognizeTextRequest()
            r.recognitionLevel = .accurate
            r.recognitionLanguages = ["tr-TR", "en-US"]
            r.usesLanguageCorrection = true
            try? VNImageRequestHandler(url: u).perform([r])
            let text = (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            DispatchQueue.main.async {
                if text.isEmpty { Activities.shared.show(.message(icon: "text.viewfinder", text: L("Metin bulunamadı")), for: 2); return }
                self.pb.clearContents()
                self.pb.setString(text, forType: .string)
                Activities.shared.show(.message(icon: "text.viewfinder", text: L("Metin kopyalandı")), for: 2)
            }
        }
    }

    func provider(_ c: Clip) -> NSItemProvider {
        switch c.kind {
        case .image, .files:
            if let u = c.kind == .files ? c.paths.first.map({ URL(fileURLWithPath: $0) }) : imageURL(c) { return NSItemProvider(contentsOf: u) ?? NSItemProvider() }
            return NSItemProvider()
        default: return NSItemProvider(object: c.text as NSString)
        }
    }

    /// Sends ⌘V to the front app. Needs the Accessibility permission.
    static func paste() { Keys.command(9) }
}

enum AppPaths {
    static let support: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true ? "Centik-dev" : "Centik")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
}

#if DEV
extension Clipboard {
    func sample(_ clips: [Clip], images: [String: Data]) {
        images.forEach { try? $1.write(to: dir.appendingPathComponent($0)) }
        items = clips
    }
}
#endif
