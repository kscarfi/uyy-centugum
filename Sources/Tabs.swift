import SwiftUI

// MARK: Music

struct MediaTab: View {
    let model: NotchModel
    @ObservedObject private var media = Media.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let t = media.track {
            HStack(spacing: 20) {
                Button { media.openPlayer(); model.dismiss() } label: {
                    Artwork(image: media.artwork, size: 216, radius: Theme.radius)
                        .id(media.artwork).transition(.opacity)
                        .scaleEffect(t.playing || reduceMotion ? 1 : 0.9)
                        .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
                }
                .buttonStyle(.press)
                .animation(Motion.tab, value: t.playing)
                .animation(.easeOut(duration: 0.3), value: media.artwork)
                .help(media.playerName.map { "\($0) uygulamasını aç" } ?? "")
                .accessibilityLabel(media.playerName.map { "\($0) uygulamasını aç" } ?? "Oynatıcıyı aç")
                VStack(alignment: .leading, spacing: 0) {
                    Text(t.title).font(.title2.weight(.semibold)).lineLimit(1).help(t.title).contentTransition(.opacity)
                    Text([t.artist, media.playerName ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.body).foregroundStyle(Theme.secondary).lineLimit(1).padding(.top, 2)
                    Spacer(minLength: 6)
                    if t.duration > 0 { Scrubber(track: t) }
                    HStack(spacing: 18) {
                        Spacer()
                        SkipButton(icon: "backward.fill", label: "Önceki") { media.previous() }
                        Button { media.toggle() } label: {
                            Image(systemName: t.playing ? "pause.fill" : "play.fill").font(.system(size: 32)).contentTransition(.symbolEffect(.replace.downUp))
                                .frame(width: 54, height: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(.press).keyboardShortcut(.space, modifiers: [])
                        .help(t.playing ? "Duraklat" : "Çal").accessibilityLabel(t.playing ? "Duraklat" : "Çal")
                        SkipButton(icon: "forward.fill", label: "Sonraki") { media.next() }
                        Spacer()
                    }
                    Spacer(minLength: 4)
                    VolumeRow()
                }
                .frame(height: 212)
            }
            .animation(.easeOut(duration: 0.25), value: t.title)
            .frame(maxHeight: .infinity)
        } else if media.failed {
            Empty(icon: "exclamationmark.triangle", title: "Oynatıcıya bağlanılamadı", detail: "macOS çalan medyayı paylaşmadı.") {
                Button("Tekrar Dene") { media.retry() }.buttonStyle(PillButton())
            }
        } else {
            Empty(icon: "music.note", title: "Şu an bir şey çalmıyor", detail: "Spotify, Müzik ya da tarayıcıda bir şey başlatınca burada görünür.") {
                if let p = ["com.spotify.client", "com.apple.Music"].lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first {
                    Button(p.path.contains("Spotify") ? "Spotify'ı Aç" : "Müzik'i Aç") { Dock.shared.launch(p.path); model.dismiss() }.buttonStyle(PillButton())
                }
            }
        }
    }
}

private struct SkipButton: View {
    let icon: String, label: String
    let action: () -> Void
    @State private var taps = 0
    var body: some View {
        Button { taps += 1; action() } label: {
            Image(systemName: icon).font(.system(size: 21)).symbolEffect(.bounce, options: .speed(1.6), value: taps).frame(width: 48, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.press).help(label).accessibilityLabel(label)
    }
}

private struct Scrubber: View {
    let track: Media.Track
    @State private var preview: Double?
    var body: some View {
        TimelineView(.periodic(from: .now, by: track.playing ? 0.5 : 60)) { ctx in
            let pos = preview ?? track.position(at: ctx.date)
            VStack(spacing: 0) {
                BarSlider(label: "Konum", value: pos / track.duration, height: 6, spoken: "\(clock(pos)) / \(clock(track.duration))",
                          onEnd: { Media.shared.seek(to: $0 * track.duration); preview = nil }) { preview = $0 * track.duration }
                HStack { Text(clock(pos)); Spacer(); Text("-" + clock(track.duration - pos)) }
                    .font(.subheadline).monospacedDigit().foregroundStyle(Theme.secondary).padding(.top, -3).accessibilityHidden(true)
            }
        }
    }
}

private struct VolumeRow: View {
    @ObservedObject private var s = SystemControls.shared
    var body: some View {
        HStack(spacing: 8) {
            IconButton(icon: s.muted || s.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", label: s.muted ? "Sesi aç" : "Sesi kapat") { s.toggleMute() }
            if s.canSetVolume { BarSlider(label: "Ses", value: s.muted ? 0 : Double(s.volume), height: 6) { s.setVolume(Float($0)) } }
            else { Text("Bu çıkışın sesi kendi düğmesinden ayarlanır").font(.callout).foregroundStyle(Theme.secondary); Spacer() }
            OutputMenu()
        }
    }
}

private struct OutputMenu: View {
    @ObservedObject private var s = SystemControls.shared
    var body: some View {
        let current = s.outputs.first { $0.id == s.outputID }
        Menu {
            Section("Ses çıkışı") {
                ForEach(s.outputs) { o in
                    Button { s.selectOutput(o.id) } label: { Label(o.id == s.outputID ? "✓ \(o.name)" : o.name, systemImage: o.icon) }
                }
            }
        } label: {
            Image(systemName: current?.icon ?? "hifispeaker").font(.system(size: 13, weight: .medium))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 28, height: 26)
        .help("Ses çıkışı: \(current?.name ?? "yok")")
        .accessibilityLabel("Ses çıkışı, \(current?.name ?? "yok")")
    }
}

// MARK: Clipboard

struct ClipboardTab: View {
    @ObservedObject var model: NotchModel
    @FocusState private var searching: Bool
    @ObservedObject private var board = Clipboard.shared
    @ObservedObject private var settings = Settings.shared
    @State private var copied: UUID?
    @State private var confirmClear = false
    @AppStorage("clipShowsSnippets") private var showSnippets = false
    @ObservedObject private var queue = PasteQueue.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Choice(options: [("Geçmiş", false), ("Hazır", true)], value: $showSnippets).padding(2).background(Capsule().fill(Theme.card))
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary)
                    if !showSnippets, let f = board.filter {
                        Button { board.filter = nil } label: {
                            HStack(spacing: 4) { FilterIcon(filter: f); Text(f.title).lineLimit(1).frame(maxWidth: 110); Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.secondary) }
                                .font(.callout.weight(.medium)).fixedSize().padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(Color.accentColor.opacity(0.75))).contentShape(Capsule())
                        }
                        .buttonStyle(.press).padding(.leading, -2).help("Süzgeci kaldır").accessibilityLabel("\(f.title) süzgecini kaldır").transition(.pop)
                    }
                    TextField("", text: $board.query).textFieldStyle(.plain).modifier(Hint(text: showSnippets ? "Hazır metinlerde ara" : "Panoda ara", shown: board.query.isEmpty)).focused($searching).accessibilityLabel("Panoda ara")
                    if !board.query.isEmpty { IconButton(icon: "xmark.circle.fill", label: "Aramayı temizle", size: 20, glyph: 12) { board.query = "" } }
                    if !showSnippets, !board.items.isEmpty { filters }
                }
                .font(.body).padding(.horizontal, 10).frame(height: 28)
                .background(Capsule().fill(Theme.card))
                if showSnippets {
                    Button("Yeni") { model.adding = .snippet(nil) }.buttonStyle(PillButton())
                } else {
                if board.deleted != nil && !confirmClear {
                    Text("Silindi").font(.callout).foregroundStyle(Theme.secondary)
                    Button("Geri Al") { board.undoDelete() }.buttonStyle(PillButton())
                }
                if confirmClear {
                    Text("Sabitlenenler kalır").font(.callout).foregroundStyle(Theme.secondary)
                    Button("Hepsini Sil") { board.clearUnpinned(); confirmClear = false }.buttonStyle(PillButton(prominent: true))
                    Button("Vazgeç") { confirmClear = false }.buttonStyle(PillButton())
                } else {
                    IconButton(icon: "list.number", label: queue.active ? "Sıralı yapıştırmayı bitir" : "Sıralı yapıştırma: birkaç şey kopyala, sırayla yapıştır (⌃⌥S)", active: queue.active, size: 28, glyph: 14) { queue.toggle(); if queue.active { model.dismiss() } }
                    IconButton(icon: settings.clipPaused ? "play.circle" : "pause.circle", label: settings.clipPaused ? "Kaydetmeye devam et" : "Kaydı duraklat", active: settings.clipPaused, size: 28, glyph: 15) { settings.clipPaused.toggle() }
                    IconButton(icon: "trash", label: "Geçmişi temizle", size: 28) { confirmClear = true }.disabled(board.items.allSatisfy(\.pinned))
                }
                }
            }
            if queue.active {
                HStack { Image(systemName: "list.number"); Text(queue.items.isEmpty ? "Sırayla kopyala, sonra ⌘V ile aynı sırada yapıştır." : "Sırada \(queue.items.count) öğe var. ⌘V sıradakini yapıştırır."); Spacer(); Button("Bitir") { queue.stop() }.buttonStyle(.plain).fontWeight(.semibold) }
                    .font(.callout).foregroundStyle(.yellow)
            }
            if settings.clipPaused {
                HStack { Image(systemName: "pause.circle.fill"); Text("Kayıt duraklatıldı. Yeni kopyaladıkların eklenmiyor.") }
                    .font(.callout).foregroundStyle(Theme.warn).frame(maxWidth: .infinity, alignment: .leading)
            }
            if showSnippets { snippets }
            else if board.items.isEmpty {
                Empty(icon: "doc.on.clipboard", title: "Pano geçmişi boş", detail: "Kopyaladığın metin, görsel ve dosyalar burada birikir.\nParola yöneticilerinin gizli işaretlediği içerik kaydedilmez.")
            } else if board.filtered.isEmpty, board.query.isEmpty, let f = board.filter {
                Empty(icon: f.icon, title: "\(f.title) boş", detail: "Bu süzgece uyan bir şey kopyalamadın.") { Button("Hepsini Göster") { board.filter = nil }.buttonStyle(PillButton()) }
            } else if board.filtered.isEmpty {
                Empty(icon: "magnifyingglass", title: "Sonuç yok", detail: "“\(board.query)” ile eşleşen bir şey kopyalamadın.")
            } else {
                ScrollViewReader { reader in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(board.filtered) { c in ClipCard(clip: c, copied: copied == c.id, selected: board.selected?.id == c.id, model: model) { plain in use(c, plain: plain) } }
                    }
                    .padding(.bottom, 14)
                    .animation(Motion.tab, value: board.items)
                }
                .modifier(FadingScroll())
                .onChange(of: board.selection) { if let c = board.selected { reader.scrollTo(c.id) } }
                }
            }
        }
        .onAppear { if model.keyboard { searching = true } }
        .onChange(of: board.focus) { searching = true }
        .onChange(of: board.submit) { if let c = board.selected { use(c, plain: false) } }
        .onDisappear { board.query = ""; board.filter = nil; board.selection = nil }
        .animation(Motion.tab, value: board.filter)
    }

    private var filters: some View {
        Menu {
            Picker("Göster", selection: $board.filter) {
                Text("Hepsi").tag(Clipboard.Filter?.none)
                ForEach([Clip.Kind.image, .link, .text, .files, .color], id: \.self) { k in let f = Clipboard.Filter.kind(k); Label(f.title, systemImage: f.icon).tag(Optional(f)) }
            }
            .pickerStyle(.inline)
            if !board.sources.isEmpty {
                Picker("Kopyalandığı uygulama", selection: $board.filter) { ForEach(board.sources, id: \.self) { id in let f = Clipboard.Filter.app(id); Label { Text(f.title) } icon: { FilterIcon(filter: f) }.tag(Optional(f)) } }.pickerStyle(.inline)
            }
        } label: { Image(systemName: "line.3.horizontal.decrease").font(.system(size: 12, weight: .medium)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 22, height: 22)
            .help("Türe ya da uygulamaya göre süz").accessibilityLabel("Panoyu süz")
    }

    @ViewBuilder private var snippets: some View {
        let q = Search.fold(board.query), found = settings.snippets.filter { q.isEmpty || Search.score(q, Search.fold($0.name + " " + $0.text)) > 0 }
        if settings.snippets.isEmpty {
            Empty(icon: "text.quote", title: "Sık yazdıkların burada dursun", detail: "Adresin, hazır yanıtların, prompt'ların. Tıklayınca kopyalanır.") { Button("Hazır Metin Ekle") { model.adding = .snippet(nil) }.buttonStyle(PillButton(prominent: true)) }
        } else if found.isEmpty {
            Empty(icon: "magnifyingglass", title: "Sonuç yok", detail: "“\(board.query)” ile eşleşen hazır metin yok.")
        } else {
            ScrollView { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) { ForEach(found) { SnippetCard(snippet: $0, model: model) } }.padding(.bottom, 14).animation(Motion.tab, value: settings.snippets) }
                .modifier(FadingScroll())
        }
    }

    private func use(_ c: Clip, plain: Bool) {
        board.copy(c, plain: plain)
        Haptic.tap()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: "Kopyalandı", .priority: NSAccessibilityPriorityLevel.high.rawValue])
        ClipPreview.hover(c, false, model: model)
        if settings.autoPaste && Access.trusted() {
            model.close() // the front app must have the keyboard back before pasting
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { Clipboard.paste() }
        } else if model.keyboard || model.hasKeyboard(), !model.pinned {
            // Give the keyboard back at once, so an immediate ⌘V reaches the user's own app.
            model.close()
            Activities.shared.show(.message(icon: "checkmark.circle.fill", text: "Kopyalandı"), for: 1.2)
        } else {
            copied = c.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { copied = nil; model.dismiss() }
        }
    }
}

private struct FilterIcon: View {
    let filter: Clipboard.Filter
    var body: some View {
        if case .app(let id) = filter, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: { let i = NSWorkspace.shared.icon(forFile: u.path).copy() as! NSImage; i.size = NSSize(width: 14, height: 14); return i }())
        } else { Image(systemName: filter.icon).font(.system(size: 11, weight: .medium)) }
    }
}

private struct ClipCard: View {
    let clip: Clip
    let copied: Bool
    let selected: Bool
    let model: NotchModel
    let use: (Bool) -> Void
    @State private var hover = false
    private var board: Clipboard { .shared }

    var body: some View {
        Button { use(false) } label: {
            ZStack(alignment: .topLeading) {
                content
                if copied {
                    Label("Kopyalandı", systemImage: "checkmark").labelStyle(TightLabel(spacing: 5)).font(.callout.weight(.semibold))
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.78))
                }
            }
            .frame(maxWidth: .infinity).frame(height: 76)
            .background(hover ? Theme.cardHover : Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.press)
        .overlay { if selected { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white, lineWidth: 2) } }
        .overlay(alignment: .topTrailing) {
            if (hover || clip.pinned) && !copied {
                HStack(spacing: 0) {
                    IconButton(icon: clip.pinned ? "pin.fill" : "pin", label: clip.pinned ? "Sabitlemeyi kaldır" : "Üstte sabitle", active: clip.pinned, size: 24, glyph: 11) { board.togglePin(clip) }
                    if hover { IconButton(icon: "xmark", label: "Sil", size: 24, glyph: 11) { board.delete(clip) } }
                }
                .background(Capsule().fill(Color.black.opacity(0.75))).padding(4)
            }
        }
        .onHover { hover = $0; ClipPreview.hover(clip, $0, model: model) }
        .animation(Motion.quick, value: hover).animation(Motion.quick, value: copied)
        .onDrag { board.provider(clip) }
        .help(ClipPreview.worth(clip) && Settings.shared.previews ? "" : clip.kind == .image ? "Kopyala" : String(clip.label.prefix(400)))
        .accessibilityLabel("\(clip.label.prefix(120))\(clip.pinned ? ", sabitlendi" : "")")
        .accessibilityHint("Yeniden kopyalar")
        .accessibilityAction(named: clip.pinned ? "Sabitlemeyi kaldır" : "Üstte sabitle") { board.togglePin(clip) }
        .accessibilityAction(named: "Sil") { board.delete(clip) }
        .contextMenu {
            Button("Kopyala") { use(false) }
            if clip.rtf != nil || clip.html != nil { Button("Biçimsiz Kopyala") { use(true) } }
            if clip.kind == .link, let u = URL(string: clip.text.trimmingCharacters(in: .whitespacesAndNewlines)) { Button("Bağlantıyı Aç") { NSWorkspace.shared.open(u); model.dismiss() } }
            if board.imageURL(clip) != nil { Button("Görseldeki Metni Kopyala") { board.copyText(in: clip); model.dismiss() } }
            if let u = board.imageURL(clip) { Button("Önizleme'de Aç") { NSWorkspace.shared.open(u); model.dismiss() } }
            if clip.kind == .files { Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting(clip.paths.map { URL(fileURLWithPath: $0) }); model.dismiss() } }
            if clip.kind == .files { Button("Rafa Koy") { Shelf.shared.add(clip.paths.map { URL(fileURLWithPath: $0) }) } }
            if [.text, .link].contains(clip.kind) {
                Button("Hazır Metin Yap…") { model.draftText = clip.text; model.adding = .snippet(nil) }
                Menu("Claude ile") {
                    ForEach([("Özetle", "Şunu kısaca özetle:"), ("Türkçeye Çevir", "Şunu Türkçeye çevir:"), ("İngilizceye Çevir", "Şunu İngilizceye çevir:"), ("Yazımı Düzelt", "Şu metnin yazım ve anlatımını düzelt, anlamını değiştirme:"), ("Açıkla", "Şunu basitçe açıkla:")], id: \.0) { a in
                        Button(a.0) { Claude.shared.new(.chat, prompt: a.1 + "\n\n" + clip.text); model.dismiss() }
                    }
                    Divider()
                    Button("Yeni Sohbette Aç") { Claude.shared.new(.chat, prompt: clip.text); model.dismiss() }
                }
            }
            Divider()
            Button(clip.pinned ? "Sabitlemeyi Kaldır" : "Üstte Sabitle") { board.togglePin(clip) }
            Button("Sil") { board.delete(clip) }
        }
    }

    @ViewBuilder private var content: some View {
        if let img = board.imageURL(clip) != nil ? board.thumbnail(clip) : nil {
            Color.clear.overlay { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }.clipped()
                .overlay(alignment: .bottomLeading) {
                    Text(clip.pixels ?? clip.label).font(.subheadline.weight(.medium)).lineLimit(1).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.75))).padding(5)
                }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                switch clip.kind {
                case .color:
                    RoundedRectangle(cornerRadius: 6).fill(Color(hex: clip.text)).overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.3)))
                    Text(clip.text.trimmingCharacters(in: .whitespacesAndNewlines)).font(.system(size: 12, design: .monospaced))
                case .files:
                    Image(nsImage: NSWorkspace.shared.icon(forFile: clip.paths.first ?? "/")).resizable().frame(width: 30, height: 30)
                    Text(clip.label).font(.callout).lineLimit(2)
                case .link:
                    Label(URL(string: clip.text.trimmingCharacters(in: .whitespacesAndNewlines))?.host() ?? "Bağlantı", systemImage: "link").labelStyle(TightLabel()).font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(1)
                    Text(clip.text).font(.callout).lineLimit(3)
                default:
                    Text(clip.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)).font(.callout).lineLimit(4)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(9).padding(.trailing, clip.pinned ? 18 : 0)
        }
    }
}

extension Color {
    init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# \n\t"))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        let v = UInt32(h, radix: 16) ?? 0
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}

// MARK: Controls

struct ControlsTab: View {
    let model: NotchModel
    @ObservedObject private var s = SystemControls.shared
    @ObservedObject private var displays = Displays.shared

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Switch(icon: "wifi", title: "Wi-Fi", on: s.wifi, tint: .blue) { s.toggleWifi() }
                Switch(icon: "", title: "Bluetooth", on: s.bluetooth, tint: .blue, offText: s.bluetoothAllowed ? "Kapalı" : "İzin ver") { s.toggleBluetooth() }
                Switch(icon: "circle.lefthalf.filled", title: "Koyu Mod", on: s.dark, tint: .indigo) { s.toggleDark() }
                Switch(icon: "moon.fill", title: "Night Shift", on: s.nightShift, tint: .orange) { s.toggleNightShift() }
            }
            .frame(height: 58)
            sliders.frame(height: 70)
            HStack(spacing: 10) {
                Round(icon: "cup.and.saucer.fill", title: "Uyanık Tut", on: s.awake) { s.toggleAwake() }
                Round(icon: s.micMuted == true ? "mic.slash.fill" : "mic.fill", title: s.micMuted == true ? "Mikrofon Kapalı" : "Mikrofon", on: s.micMuted == true, tint: .red) { s.toggleMic() }
                Round(icon: "eyedropper", title: "Renk Seç") { model.close(); s.pickColor() }
                Round(icon: "camera.viewfinder", title: "Ekran Görüntüsü") { model.close(); s.screenshot() }
                Round(icon: "lock.fill", title: "Kilitle") { model.close(); s.lock() }
            }
            .frame(height: 68)
        }
        .onAppear { displays.scan() }
    }

    /// One slider per display, then sound. Beyond four they scroll sideways.
    private var sliders: some View {
        GeometryReader { g in
            let n = CGFloat(min(displays.items.count + 1, 4)), w = (g.size.width - 10 * (n - 1)) / n
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(displays.items) { d in brightness(d).frame(width: w) }
                    sound.frame(width: w)
                }
                .frame(height: g.size.height)
            }
            .scrollIndicators(.never).scrollDisabled(displays.items.count < 4)
        }
        .animation(Motion.tab, value: displays.items.map(\.id))
    }

    private func brightness(_ d: Displays.Item) -> some View {
        Module(padding: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(d.name).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.middle).frame(height: 16)
                BarSlider(label: "\(d.name) parlaklığı", value: d.value, height: 22, icon: "sun.max.fill") { displays.set(d.id, $0) }
            }
        }
        .help(d.way == .software ? "\(d.name): bu ekran parlaklık komutu almıyor, görüntü karartılır" : d.name)
    }

    private var sound: some View {
        Module(padding: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack { Text("Ses").font(.callout.weight(.semibold)); Spacer(); OutputMenu().frame(height: 14) }.frame(height: 16)
                if s.canSetVolume {
                    BarSlider(label: "Ses", value: s.muted ? 0 : Double(s.volume), height: 22, icon: s.muted || s.volume == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill") { s.setVolume(Float($0)) }
                } else { Text("Çıkışın kendi düğmesinden ayarlanır").font(.callout).foregroundStyle(Theme.secondary).lineLimit(2) }
            }
        }
    }
}

/// Control Center's switch: a round symbol that fills with colour when on.
private struct Switch: View {
    let icon: String, title: String, on: Bool?, tint: Color
    var offText = "Kapalı"
    let press: () -> Void
    @State private var hover = false
    var body: some View {
        let lit = on == true
        Button { Haptic.tap(); press() } label: {
            HStack(spacing: 9) {
                Group {
                    if icon.isEmpty, let b = NSImage(named: NSImage.bluetoothTemplateName) { Image(nsImage: b).renderingMode(.template).resizable().aspectRatio(contentMode: .fit).frame(height: 17) }
                    else { Image(systemName: icon).font(.system(size: 14, weight: .semibold)).symbolEffect(.bounce, value: Motion.reduced ? false : lit) }
                }
                    .frame(width: 34, height: 34).background(Circle().fill(lit ? tint : Color.white.opacity(0.16)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.callout.weight(.semibold)).lineLimit(1)
                    Text(on == nil ? "Kullanılamıyor" : lit ? "Açık" : offText).font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(1).contentTransition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? Theme.cardHover : Theme.card)).contentShape(Rectangle())
        }
        .buttonStyle(.press).disabled(on == nil).opacity(on == nil ? 0.5 : 1)
        .onHover { hover = $0 }
        .animation(Motion.quick, value: lit).animation(Motion.quick, value: hover)
        .accessibilityLabel(title).accessibilityValue(lit ? "açık" : offText.lowercased()).accessibilityAddTraits(.isToggle)
    }
}

private struct Round: View {
    let icon: String, title: String
    var on: Bool?
    var tint = Color.orange
    let press: () -> Void
    @State private var hover = false
    var body: some View {
        let lit = on == true
        Button { Haptic.tap(); press() } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium)).contentTransition(on == nil ? .identity : .symbolEffect(.replace)).frame(height: 22)
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.9)
            }
            .foregroundStyle(lit ? (tint == .red ? .white : .black) : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(lit ? AnyShapeStyle(tint == .red ? Color(red: 0.78, green: 0.13, blue: 0.13) : tint) : AnyShapeStyle(hover ? Theme.cardHover : Theme.card))).contentShape(Rectangle())
        }
        .buttonStyle(.press).onHover { hover = $0 }
        .animation(Motion.quick, value: lit).animation(Motion.quick, value: hover)
        .accessibilityLabel(title).accessibilityValue(on == nil ? "" : lit ? "açık" : "kapalı").accessibilityAddTraits(on == nil ? [] : .isToggle)
    }
}

// MARK: Claude

struct ClaudeTab: View {
    let model: NotchModel
    @ObservedObject private var claude = Claude.shared
    @AppStorage("claudeTarget") private var toCode = false
    @FocusState private var typing: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            limits.frame(width: 262)
            VStack(alignment: .leading, spacing: 10) {
                composer
                if let issue = claude.serviceIssue {
                    Button { claude.openStatus(); model.dismiss() } label: { Label(issue, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Theme.warn) }.buttonStyle(.plain)
                }
                recents
            }
        }
        .onAppear { claude.appeared() }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("", text: $claude.draft, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...2).focused($typing).onSubmit(send)
                    .modifier(Hint(text: toCode ? "Claude Code'a ne yaptıralım?" : "Claude'a bir şey sor", shown: claude.draft.isEmpty))
                    .accessibilityLabel("Claude'a mesaj")
                IconButton(icon: "arrow.up.circle.fill", label: claude.draft.isEmpty ? "Boş başlat" : "Claude'da aç", active: true, size: 28, glyph: 20, action: send)
            }
            if claude.installed { Choice(options: [("Sohbet", false), ("Code", true)], value: $toCode).padding(.leading, -8) }
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card))
        .onTapGesture { typing = true }
    }

    private func send() {
        claude.new(toCode && claude.installed ? .code : .chat, prompt: claude.draft.trimmingCharacters(in: .whitespacesAndNewlines))
        claude.draft = ""
        model.dismiss()
    }

    @ViewBuilder private var recents: some View {
        if claude.sessions.isEmpty {
            Text("Code oturumların burada listelenir.").font(.callout).foregroundStyle(Theme.secondary)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("Son Code oturumları").font(.callout).foregroundStyle(Theme.secondary)
                ScrollView {
                    VStack(spacing: 0) { ForEach(claude.sessions) { s in SessionRow(session: s) { claude.resume(s); model.dismiss() } } }.padding(.bottom, 14)
                }
                .modifier(FadingScroll())
            }
        }
    }

    @ViewBuilder private var limits: some View {
        switch claude.state {
        case .ready:
            Module(padding: 12) { VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Glyph(Brand.claude.rawValue, size: 14).foregroundStyle(Brand.claude.tint)
                    Text("Kullanılan limit").font(.headline)
                    Spacer()
                    IconButton(icon: "arrow.up.right", label: "Kullanım sayfasını aç", size: 24, glyph: 11) { claude.openUsagePage(); model.dismiss() }
                    if claude.refreshing { ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 24, height: 24) }
                    else { IconButton(icon: "arrow.clockwise", label: claude.updated.map { "Yenile. Son güncelleme \($0.formatted(date: .omitted, time: .shortened))" } ?? "Yenile", size: 24, glyph: 11) { claude.refresh() } }
                }
                ScrollView { VStack(spacing: 10) { ForEach(claude.limits) { LimitRow(limit: $0) } } }.scrollIndicators(.never)
            } }
        case .unknown, .loading:
            VStack(spacing: 8) { ProgressView().controlSize(.small); Text("Limitler alınıyor").font(.callout).foregroundStyle(Theme.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case .signedOut:
            Prompt(title: "Limitlerini burada gör", detail: "Claude Code'a bir kez giriş yap. Tarayıcı açılır, şifren Çentuğum'a gelmez.") {
                Button("Giriş Yap") { claude.signIn() }.buttonStyle(PillButton(prominent: true))
                Button("Web'de Gör") { claude.openUsagePage(); model.dismiss() }.buttonStyle(PillButton())
            }
        case .signingIn:
            Prompt(title: "Tarayıcıda girişi tamamla", detail: "Onayladığında limitlerin burada görünür.") { Button("Vazgeç") { claude.cancelSignIn() }.buttonStyle(PillButton()) }
        case .noCLI:
            Prompt(title: "Claude Code gerekli", detail: "Limitler Claude Code üzerinden okunur. Kurduktan sonra yenile.") {
                Button("Nasıl Kurulur") { claude.openInstallGuide(); model.dismiss() }.buttonStyle(PillButton(prominent: true))
                Button("Yenile") { claude.refresh() }.buttonStyle(PillButton())
            }
        case .noLimits:
            Prompt(title: "Limit bilgisi gelmedi", detail: "Bu hesap için plan limiti yok ya da şu an okunamıyor.") {
                Button("Yenile") { claude.refresh() }.buttonStyle(PillButton())
                Button("Web'de Gör") { claude.openUsagePage(); model.dismiss() }.buttonStyle(PillButton())
            }
        case .failed(let why):
            Prompt(title: "Limitler okunamadı", detail: why) { Button("Tekrar Dene") { claude.refresh() }.buttonStyle(PillButton()) }
        }
    }

    private struct Prompt<A: View>: View {
        let title: String, detail: String
        @ViewBuilder var actions: () -> A
        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(spacing: 8) { actions() }
            }
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card))
        }
    }
}

private struct LimitRow: View {
    let limit: Claude.Limit
    private var color: Color { limit.percent >= 90 ? Theme.danger : limit.percent >= 75 ? Theme.warn : .green }
    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle().stroke(color.opacity(0.25), lineWidth: 5)
                Circle().trim(from: 0, to: min(1, Double(limit.percent) / 100)).stroke(color, style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                if limit.percent >= 90 { Image(systemName: "exclamationmark").font(.system(size: 12, weight: .bold)).foregroundStyle(color) }
            }
            .frame(width: 34, height: 34).padding(2.5)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(limit.name).font(.callout.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 2)
                    Text("%\(limit.percent)").font(.callout.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
                }
                Text(resets ?? "Kullanıldı").font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(1)
            }
        }
        .animation(Motion.tab, value: limit.percent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(limit.name)
        .accessibilityValue("yüzde \(limit.percent) kullanıldı. \(resets ?? "")")
    }
    private var resets: String? {
        guard let d = limit.resets else { return limit.resetText.map { "Yenilenme: \($0)" } }
        let time = d.formatted(.dateTime.hour().minute())
        let left = d.timeIntervalSinceNow
        if left <= 0 { return "Yenilendi" }
        if left < 86400 {
            let h = Int(left) / 3600, m = Int(left) / 60 % 60
            return "\(h > 0 ? "\(h) sa " : "")\(m) dk sonra yenilenir"
        }
        return "\(d.formatted(.dateTime.weekday(.wide))) \(time) yenilenir"
    }
}

private struct SessionRow: View {
    let session: Claude.Session
    let open: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Text(session.title).font(.callout.weight(.medium)).lineLimit(1)
                Spacer(minLength: 4)
                Text((session.folder.isEmpty ? "" : session.folder + " · ") + session.date.formatted(.relative(presentation: .numeric, unitsStyle: .narrow)))
                    .font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(1).layoutPriority(-1)
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8).fill(hover ? Theme.card : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(session.title)
    }
}
