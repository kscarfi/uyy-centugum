import SwiftUI
import UniformTypeIdentifiers

/// Screens that take the place of the tabs for a while.
enum AddKind: Hashable { case tabs, whatsapp, rename(String), search, note, snippet(UUID?), space(String?), selection, strip(UUID?), mirror }

struct PinIcon: View {
    let pin: Pin
    let size: CGFloat
    @ObservedObject private var dock = Dock.shared
    var body: some View {
        switch pin.kind {
        case .app:
            Image(nsImage: dock.icon(pin) ?? NSImage()).resizable().interpolation(.high).frame(width: size, height: size).opacity(dock.missing(pin) ? 0.35 : 1)
        case .tab:
            // Same optical size as an app icon, which has a margin of its own.
            badged(tile { if let i = dock.icon(pin) { Image(nsImage: i).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(i.size.width < 64 ? size * 0.16 : 0) } else { letter } })
        case .whatsapp:
            // WhatsApp's own mark on a tile like every other icon; the chat's initials tell them apart.
            let r = RoundedRectangle(cornerRadius: size * 0.19, style: .continuous)
            ZStack {
                r.fill(LinearGradient(colors: [Color(red: 0.36, green: 0.93, blue: 0.50), Color(red: 0.07, green: 0.71, blue: 0.29)], startPoint: .top, endPoint: .bottom))
                Glyph(Brand.whatsapp.rawValue, size: size * 0.48).foregroundStyle(.white)
            }
            .frame(width: size * 0.82, height: size * 0.82)
            .overlay(alignment: .bottomTrailing) {
                Text(initials).font(.system(size: size * 0.2, weight: .bold, design: .rounded)).foregroundStyle(.white).padding(.horizontal, size * 0.05)
                    .frame(minWidth: size * 0.34, minHeight: size * 0.34).background(Capsule().fill(Color(white: 0.2))).overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.5)).offset(x: size * 0.08, y: size * 0.07)
            }
            .frame(width: size, height: size)
        case .space:
            let r = RoundedRectangle(cornerRadius: size * 0.19, style: .continuous)
            ZStack { r.fill(Color.indigo.gradient); Image(systemName: "rectangle.3.group.fill").font(.system(size: size * 0.32, weight: .medium)).foregroundStyle(.white)
                letterBadge }
                .frame(width: size * 0.82, height: size * 0.82).frame(width: size, height: size)
        }
    }
    @ViewBuilder private var letterBadge: some View {
        if Settings.shared.pins.filter({ $0.kind == .space }).count > 1 {
            Text(initials).font(.system(size: size * 0.22, weight: .bold, design: .rounded)).foregroundStyle(.white).frame(width: size * 0.34, height: size * 0.34)
                .background(Circle().fill(Color.blue)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).offset(x: size * 0.07, y: size * 0.07)
        }
    }
    /// Two pages of one site look alike, so each gets its initial.
    private func badged<C: View>(_ c: C) -> some View {
        let host = URL(string: pin.target)?.host()
        let twins = dock.icon(pin) != nil && Settings.shared.pins.filter { $0.kind == .tab && URL(string: $0.target)?.host() == host }.count > 1
        return c.overlay(alignment: .bottomTrailing) {
            if twins {
                Text(initials).font(.system(size: size * 0.22, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    .frame(width: size * 0.36, height: size * 0.36).background(Circle().fill(Color.blue))
            }
        }
    }
    private var letter: some View {
        Text(initials).font(.system(size: size * 0.34, weight: .semibold, design: .rounded)).foregroundStyle(.white)
    }
    private var initials: String {
        let w = pin.name.split(separator: " ").compactMap(\.first).filter { $0.isLetter || $0.isNumber }
        return String(w.prefix(pin.kind == .whatsapp ? 2 : 1)).uppercased()
    }
    private func tile<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        let r = RoundedRectangle(cornerRadius: size * 0.19, style: .continuous)
        return ZStack { r.fill(dock.icon(pin) == nil ? AnyShapeStyle(Color.blue.gradient) : AnyShapeStyle(Color.white)); c() }
            .clipShape(r).frame(width: size * 0.82, height: size * 0.82).frame(width: size, height: size)
    }
}

/// Where each icon goes, with the Dock's magnification around the pointer.
struct DockLayout {
    let count: Int, width: CGFloat
    static let plus: CGFloat = 46
    var slot: CGFloat { min(48, (width - Self.plus - 24) / CGFloat(max(count, 1))) }
    var bar: CGFloat { slot * CGFloat(count) + Self.plus + 16 }
    var start: CGFloat { (width - bar) / 2 + 8 }

    func index(at x: CGFloat) -> Int { min(count - 1, max(0, Int((x - start) / slot))) }
    func gap(at x: CGFloat) -> Int { min(count, max(0, Int(((x - start) / slot).rounded()))) }

    func place(_ i: Int, pointer: CGFloat?) -> (x: CGFloat, scale: CGFloat) {
        let base = start + (CGFloat(i) + 0.5) * slot
        guard let p = pointer else { return (base, 1) }
        func scale(_ j: Int) -> CGFloat { let d = (start + (CGFloat(j) + 0.5) * slot - p) / 52; return 1 + 0.38 * exp(-d * d) }
        // Icons spread away from the pointer; what is under it stays put.
        var shift: CGFloat = 0
        for j in 0..<count {
            let extra = (scale(j) - 1) * slot
            let part = min(1, max(0, (p - start) / slot - CGFloat(j))) // share of j's growth left of the pointer
            if j < i { shift += extra } else if j == i { shift += extra / 2 }
            shift -= extra * part
        }
        return (base + shift, scale(i))
    }
}

extension DockLayout {
    /// The bar grows with the icons, as the Dock does.
    func edges(pointer: CGFloat?) -> (left: CGFloat, right: CGFloat) {
        guard count > 0, pointer != nil else { return (start - 8, start - 8 + bar) }
        let a = place(0, pointer: pointer), z = place(count - 1, pointer: pointer)
        return (max(0, a.x - a.scale * slot / 2 - 8), min(width, z.x + z.scale * slot / 2 + Self.plus + 8))
    }
}

struct DockStrip: View {
    @ObservedObject var model: NotchModel
    let highlight: Bool
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var dock = Dock.shared
    @State private var pointer: CGFloat?
    @State private var lifted: String? // being dragged by the user
    @State private var leaving = false
    @State private var hovered: String?
    @State private var gap: Int? // where something dragged in would land
    @State private var receiver: String? // app that would open the dragged files
    @State private var flash = 0 // says the strip's name for a moment after a change
    @State private var naming = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let barHeight: CGFloat = 54
    #if DEV
    static var sample: (pointer: CGFloat?, adding: AddKind?) = (nil, nil)
    #endif

    var body: some View {
        GeometryReader { g in
            let shown = settings.pins.filter { !(leaving && $0.id == lifted) }
            let slots = Dictionary(uniqueKeysWithValues: shown.enumerated().map { ($1.id, $0) })
            let layout = DockLayout(count: shown.count + (gap == nil ? 0 : 1), width: g.size.width)
            let baseline = g.size.height
            let lens = reduceMotion || lifted != nil || gap != nil ? nil : pointer
            let edge = layout.edges(pointer: lens)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Theme.radius + 2, style: .continuous).fill(gap != nil || highlight ? AnyShapeStyle(Color.accentColor.opacity(0.45)) : AnyShapeStyle(Theme.card))
                    .frame(width: edge.right - edge.left, height: barHeight)
                    .position(x: (edge.left + edge.right) / 2, y: baseline - barHeight / 2)
                // The tile being dragged out stays, unseen, because it owns the drag.
                ZStack(alignment: .topLeading) {
                ForEach(settings.pins) { p in
                    let i = slots[p.id] ?? 0
                    let at = layout.place(gap.map { i >= $0 ? i + 1 : i } ?? i, pointer: lens)
                    let icon = min(40, layout.slot * 0.86)
                    tile(p, index: i, icon: icon, scale: at.scale, layout: layout, height: g.size.height)
                        .frame(width: layout.slot * at.scale, height: barHeight + 14, alignment: .bottom)
                        .position(x: at.x, y: baseline - (barHeight + 14) / 2)
                        .zIndex(at.scale)
                        .transition(reduceMotion ? .opacity : .pop)
                }
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                .id(settings.stripID).transition(reduceMotion ? .opacity : .slide(settings.stripDirection))
                addButton.position(x: edge.right - DockLayout.plus / 2 - 2, y: baseline - barHeight / 2)
                Rectangle().fill(.white.opacity(0.18)).frame(width: 1, height: 28).position(x: edge.right - DockLayout.plus - 2, y: baseline - barHeight / 2)
                if settings.strips.count > 1 { pages.position(x: g.size.width / 2, y: baseline + 8) }
                if naming {
                    Text(settings.strips[settings.stripIndex].name).font(.callout.weight(.semibold)).padding(.horizontal, 11).padding(.vertical, 4)
                        .background(Capsule().fill(Color(white: 0.22))).overlay(Capsule().strokeBorder(.white.opacity(0.12))).fixedSize()
                        .position(x: g.size.width / 2, y: baseline - barHeight - 8).transition(.pop).allowsHitTesting(false).zIndex(9)
                } else if shown.isEmpty, gap == nil {
                    Text(L("Uygulama, sekme ya da sohbet ekle")).font(.callout).foregroundStyle(Theme.secondary).fixedSize()
                        .position(x: g.size.width / 2, y: baseline - barHeight - 8)
                }
            }
            .contentShape(Rectangle())
            .onChange(of: pointer.flatMap { x in lifted == nil && x > layout.start && x < layout.start + layout.slot * CGFloat(shown.count) && !shown.isEmpty ? shown[layout.index(at: x)].id : nil }) { _, id in
                hovered = id
                guard let id, let p = shown.first(where: { $0.id == id }), p.path != nil, p.path == Chrome.url?.path else { return }
                let x = Metrics.margin + layout.start + (CGFloat(layout.index(at: pointer ?? 0)) + 0.5) * layout.slot
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if hovered == id, lifted == nil { ChromeTabsList.hover(x: x, model: model) } }
            }
            .onContinuousHover(coordinateSpace: .named("dock")) { phase in
                switch phase {
                case .active(let p): let inside = p.y > 10; withAnimation(.spring(duration: pointer == nil ? 0.25 : 0.08, bounce: 0)) { pointer = inside ? p.x : nil }
                case .ended: withAnimation(.spring(duration: 0.3, bounce: 0.1)) { pointer = nil }
                }
            }
            .onDrop(of: [.fileURL, .url], delegate: DropIn(layout: DockLayout(count: settings.pins.count, width: g.size.width), gap: $gap, receiver: $receiver))
        }
        .coordinateSpace(name: "dock")
        #if DEV
        .onReceive(NotificationCenter.default.publisher(for: .init("sample"))) { _ in pointer = Self.sample.pointer; model.adding = Self.sample.adding }
        #endif
        .animation(reduceMotion ? Motion.calm : .spring(duration: 0.32, bounce: 0.22), value: settings.pins)
        .animation(Motion.tab, value: settings.stripID)
        .animation(Motion.quick, value: naming)
        .onChange(of: settings.stripID) {
            pointer = nil; naming = true; flash += 1
            let mine = flash
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { if flash == mine { naming = false } }
        }
        .animation(reduceMotion ? Motion.calm : .spring(duration: 0.32, bounce: 0.22), value: leaving)
        .animation(reduceMotion ? Motion.calm : .spring(duration: 0.28, bounce: 0.2), value: gap)
    }

    /// Page dots, as under the apps on an iPhone.
    private var pages: some View {
        HStack(spacing: 0) {
            ForEach(settings.strips) { s in
                Button { settings.show(s.id) } label: {
                    Circle().fill(.white.opacity(s.id == settings.stripID ? 0.9 : 0.3)).frame(width: 6, height: 6).frame(width: 15, height: 14).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(s.name).accessibilityLabel(L("\(s.name) şeridi")).accessibilityAddTraits(s.id == settings.stripID ? .isSelected : [])
            }
        }
        .fixedSize()
    }

    private func tile(_ p: Pin, index: Int, icon: CGFloat, scale: CGFloat, layout: DockLayout, height: CGFloat) -> some View {
        let running = dock.isRunning(p)
        let named = pointer.map { lifted == nil && layout.index(at: $0) == index && $0 > layout.start && $0 < layout.start + layout.slot * CGFloat(layout.count) } ?? false
        return Button { activate(p) } label: {
            TileLabel(pin: p, icon: icon, scale: scale, running: running, receiving: receiver == p.id, barHeight: barHeight)
        }
        .buttonStyle(.press)
        .modifier(Bounce(on: dock.bouncing == p.id && !reduceMotion))
        .overlay(alignment: .top) { if named { NameBubble(text: dock.missing(p) ? L("\(p.name) bulunamadı") : p.name) } }
        .opacity(lifted == p.id ? 0 : 1)
        .accessibilityLabel(p.name)
        .accessibilityValue(running ? L("çalışıyor") : "")
        .accessibilityAction(named: L("Sola taşı")) { settings.move(p, by: -1) }
        .accessibilityAction(named: L("Sağa taşı")) { settings.move(p, by: 1) }
        .accessibilityAction(named: L("Kaldır")) { settings.remove(p) }
        .simultaneousGesture(lift(p, layout: layout, height: height))
        .contextMenu { menu(p) }
    }

    private func lift(_ p: Pin, layout: DockLayout, height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("dock"))
            .onChanged { v in
                if lifted == nil { lifted = p.id }
                let out = v.location.y < -34 || v.location.y > height + 34
                if out != leaving { leaving = out }
                DragGhost.shared.move(p, removing: out)
                if !out { settings.move(p, to: layout.index(at: v.location.x)) }
            }
            .onEnded { _ in
                DragGhost.shared.end(poof: leaving)
                if leaving { settings.remove(p) }
                leaving = false
                DispatchQueue.main.async { lifted = nil } // after the button has ignored the release
            }
    }

    @ViewBuilder private func menu(_ p: Pin) -> some View {
        Button(L("Aç")) { activate(p) }
        if p.kind == .app {
            Button(L("Başka Uygulamayla Değiştir…")) { settings.replace(p) }
            Button(L("Finder'da Göster")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p.target)]) }
        }
        if p.kind == .tab { Button(L("Adresi Kopyala")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(p.target, forType: .string) } }
        if p.kind == .space { Button(L("Şu Anki Düzenle Güncelle…")) { model.adding = .space(p.target) } }
        Button(L("Yeniden Adlandır…")) { model.adding = .rename(p.id) }
        if settings.strips.count > 1 { Menu(L("Şuraya Taşı")) { ForEach(settings.strips.filter { $0.id != settings.stripID }) { s in Button(s.name) { settings.move(p, toStrip: s.id) } } } }
        Divider()
        Button(L("Sola Taşı")) { settings.move(p, by: -1) }.disabled(settings.pins.first?.id == p.id)
        Button(L("Sağa Taşı")) { settings.move(p, by: 1) }.disabled(settings.pins.last?.id == p.id)
        Divider()
        Button(L("Şeritten Kaldır")) { settings.remove(p) }
    }

    private func activate(_ p: Pin) {
        guard lifted == nil else { return }
        if dock.missing(p) { settings.replace(p); return }
        let cold = !dock.isRunning(p)
        dock.open(p)
        model.dismiss(after: cold && !reduceMotion ? 0.45 : 0.05)
    }

    private var addButton: some View {
        Menu {
            Button { Notches.shared.pickApps(multiple: true) { settings.addApps($0) } } label: { Label(L("Uygulama…"), systemImage: "app") }
            Button { model.adding = .tabs } label: { Label(L("Açık Chrome Sekmesi…"), systemImage: "macwindow") }.disabled(Chrome.url == nil)
            Button { model.adding = .whatsapp } label: { Label { Text(L("WhatsApp Sohbeti…")) } icon: { Image(nsImage: Brand.whatsapp.menuImage) } }
            Button { model.adding = .space(nil) } label: { Label(L("Çalışma Alanı…"), systemImage: "rectangle.3.group") }
            Divider()
            if settings.strips.count > 1 {
                Picker(L("Şerit"), selection: Binding(get: { settings.stripID }, set: { settings.show($0) })) { ForEach(settings.strips) { Text($0.name).tag($0.id) } }.pickerStyle(.inline)
            }
            Button { model.adding = .strip(nil) } label: { Label(L("Yeni Şerit…"), systemImage: "square.stack") }
            if settings.strips.count > 1 {
                Button(L("Bu Şeridi Yeniden Adlandır…")) { model.adding = .strip(settings.stripID) }
                Button(L("Bu Şeridi Sil")) { settings.removeStrip(settings.stripID) }
            }
        } label: {
            Image(systemName: "plus").font(.system(size: 15, weight: .medium))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 40, height: 40).contentShape(Rectangle())
        .help(L("Şeride ekle")).accessibilityLabel(L("Şeride ekle"))
    }
}

private struct TileLabel: View {
    let pin: Pin, icon: CGFloat, scale: CGFloat, running: Bool, receiving: Bool, barHeight: CGFloat
    var body: some View {
        PinIcon(pin: pin, size: icon).scaleEffect(scale, anchor: .bottom)
            .frame(maxWidth: .infinity).padding(.bottom, 9)
            .background(alignment: .bottom) {
                if receiving { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.6)).frame(height: barHeight - 6).padding(.bottom, 3) }
            }
            .overlay(alignment: .bottom) { if running { Circle().fill(.white.opacity(0.75)).frame(width: 4, height: 4).padding(.bottom, 3) } }
            .contentShape(Rectangle())
    }
}

private struct NameBubble: View {
    let text: String
    var body: some View {
        Text(text).font(.callout.weight(.medium)).lineLimit(1).frame(maxWidth: 220).fixedSize()
            .padding(.horizontal, 9).padding(.vertical, 3)
            .background(Capsule().fill(Color(white: 0.22))).overlay(Capsule().strokeBorder(.white.opacity(0.12)))
            .offset(y: -25).allowsHitTesting(false).transition(.opacity.animation(.easeOut(duration: 0.12)))
    }
}

private struct Bounce: ViewModifier {
    let on: Bool
    @State private var lift: CGFloat = 0
    func body(content: Content) -> some View {
        content.offset(y: lift).onChange(of: on) {
            guard on else { return }
            withAnimation(.easeOut(duration: 0.18)) { lift = -14 }
            withAnimation(.bouncy(duration: 0.3).delay(0.18)) { lift = 0 }
        }
    }
}

/// Drops from outside: apps and links make room for themselves, files open in the app under them.
private struct DropIn: DropDelegate {
    let layout: DockLayout
    @Binding var gap: Int?
    @Binding var receiver: String?
    private var adds: Bool { DragFiles.onlyApps || DragFiles.link != nil }

    func dropEntered(info: DropInfo) { update(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { update(info); return .init(operation: gap == nil && receiver == nil ? .cancel : .copy) }
    func dropExited(info: DropInfo) { gap = nil; receiver = nil }
    private func update(_ i: DropInfo) {
        if gap != nil || adds { let n = layout.gap(at: i.location.x); if gap != n { gap = n }; return }
        let pins = Settings.shared.pins
        guard !pins.isEmpty else { return }
        let p = pins[layout.index(at: i.location.x)], r = p.kind == .app ? p.id : nil
        if receiver != r { receiver = r }
    }
    func performDrop(info: DropInfo) -> Bool {
        defer { gap = nil; receiver = nil }
        if let g = gap { return DragFiles.drop(at: g) }
        if let r = receiver, let p = Settings.shared.pins.first(where: { $0.id == r }) { Dock.shared.open(DragFiles.current(), with: p); return true }
        return false
    }
}

// MARK: Adding tabs and chats

struct AddPane: View {
    let kind: AddKind
    @ObservedObject var model: NotchModel
    @State private var tabs: [Chrome.Tab]?
    @State private var failure: Chrome.Failure?
    private var query: String { model.draftQuery }
    private var name: String { model.draftName }
    private var phone: String { model.draftPhone }
    private func done() { model.adding = nil }
    @AppStorage("whatsappViaApp") private var viaApp = false
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                IconButton(icon: "chevron.left", label: L("Geri"), action: done)
                Text(title).font(.headline)
                Spacer()
                if kind == .tabs, tabs != nil { Field(label: L("Sekmelerde ara"), text: $model.draftQuery, icon: "magnifyingglass").frame(width: 220) }
            }
            switch kind {
            case .tabs: chooser
            case .whatsapp: chat
            case .rename(let id): rename { settings.rename(id, to: name) }
            case .strip(let id): rename { if let id { settings.renameStrip(id, to: name) } else { settings.addStrip(name) } }
            default: EmptyView()
            }
        }
        .onChange(of: kind, initial: true) {
            if kind == .tabs { load() }
            if case .rename(let id) = kind { model.draftName = settings.pins.first { $0.id == id }?.name ?? "" }
            if case .strip(let id?) = kind { model.draftName = settings.strips.first { $0.id == id }?.name ?? "" }
        }
    }

    private var title: String {
        switch kind {
        case .tabs: L("Chrome Sekmesi Sabitle")
        case .whatsapp: L("WhatsApp Sohbeti Sabitle")
        case .rename: L("Yeniden Adlandır")
        case .strip(let id): id == nil ? L("Yeni Şerit") : L("Şeridi Yeniden Adlandır")
        default: ""
        }
    }

    private func rename(_ save: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Labeled(L("Ad")) { Field(label: kind == .strip(nil) ? L("İş, Kişisel, Okul") : L("Ad"), text: $model.draftName) }.frame(width: 320)
            if case .strip = kind { Text(L("Şeridin üstünde iki parmakla yana kaydırınca ya da alttaki noktalara tıklayınca şeritler arasında geçersin.")).font(.callout).foregroundStyle(Theme.secondary) }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(L("Kaydet")) { save(); done() }.buttonStyle(PillButton(prominent: true)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty).keyboardShortcut(.defaultAction)
            }
        }
    }

    private static let appInstalled = URL(string: "whatsapp://send").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } != nil

    private func load() {
        failure = nil
        Chrome.tabs { r in
            switch r {
            case .success(let t): tabs = t
            case .failure(let f): failure = f
            }
        }
    }

    @ViewBuilder private var chooser: some View {
        if let failure {
            switch failure {
            case .notRunning: Empty(icon: "macwindow", title: L("Chrome açık değil"), detail: L("Sabitlemek istediğin sekmeyi açıp tekrar dene.")) { Button(L("Tekrar Dene")) { load() }.buttonStyle(PillButton()) }
            case .denied: Empty(icon: "hand.raised", title: L("Chrome izni gerekiyor"), detail: L("Sekmeleri görebilmek için Otomasyon'da Google Chrome'u aç.")) { Button(L("Ayarları Aç")) { Chrome.openPermission(); model.dismiss() }.buttonStyle(PillButton(prominent: true)) }
            case .other: Empty(icon: "exclamationmark.triangle", title: L("Sekmeler okunamadı"), detail: L("Chrome yanıt vermedi.")) { Button(L("Tekrar Dene")) { load() }.buttonStyle(PillButton()) }
            }
        } else if let tabs {
            let hits = query.isEmpty ? tabs : tabs.filter { $0.title.localizedStandardContains(query) || $0.url.localizedStandardContains(query) }
            if hits.isEmpty { Empty(icon: "macwindow", title: L("Sekme bulunamadı"), detail: query.isEmpty ? L("Chrome'da açık bir web sayfası yok.") : L("“\(query)” ile eşleşen açık sekme yok.")) }
            else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(hits) { t in
                            if let p = Pin.tab(t.url, title: t.title, chromeID: t.id) {
                                Row(pin: p, detail: URL(string: t.url)?.host() ?? "", added: settings.pins.contains { $0.id == p.id }) { settings.add([p]); done() }
                            }
                        }
                    }
                    .padding(.bottom, 14)
                }
                .modifier(FadingScroll())
            }
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var chat: some View {
        let pin = Pin.whatsapp(name: name, phone: phone, viaApp: viaApp && Self.appInstalled)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Labeled(L("Ad")) { Field(label: L("Ayşe"), text: $model.draftName) }
                Labeled(L("Telefon")) { Field(label: L("0532 000 00 00"), text: $model.draftPhone) }
            }
            if Self.appInstalled {
                HStack(spacing: 8) {
                    Text(L("Şurada aç")).font(.callout.weight(.medium)).foregroundStyle(Theme.secondary)
                    Choice(options: [("WhatsApp Web", false), (L("WhatsApp uygulaması"), true)], value: $viaApp)
                }
            }
            Text(!phone.isEmpty && pin == nil ? L("Numara eksik görünüyor. Yurt dışı numaralarını + ile yaz.")
                 : L("Kişilerle olan sohbetler sabitlenebilir. Grupların numarası olmadığı için WhatsApp buna izin vermiyor."))
                .font(.callout).foregroundStyle(!phone.isEmpty && pin == nil ? Theme.warn : Theme.secondary)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(L("Sabitle")) { if let pin { settings.add([pin]); done() } }.buttonStyle(PillButton(prominent: true)).disabled(pin == nil).keyboardShortcut(.defaultAction)
            }
        }
    }

    private struct Labeled<C: View>: View {
        let label: String, content: C
        init(_ l: String, @ViewBuilder _ c: () -> C) { label = l; content = c() }
        var body: some View { VStack(alignment: .leading, spacing: 5) { Text(label).font(.callout.weight(.medium)).foregroundStyle(Theme.secondary); content } }
    }

    private struct Row: View {
        let pin: Pin, detail: String, added: Bool
        let add: () -> Void
        @State private var hover = false
        var body: some View {
            Button(action: add) {
                HStack(spacing: 8) {
                    PinIcon(pin: pin, size: 24)
                    Text(pin.name).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(detail).font(.callout).foregroundStyle(Theme.secondary).lineLimit(1)
                    Image(systemName: added ? "checkmark" : "plus.circle.fill").foregroundStyle(added ? Theme.secondary : .white).opacity(hover || added ? 1 : 0.5)
                }
                .font(.body).padding(.horizontal, 8).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hover ? Theme.card : .clear)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(added).onHover { hover = $0 }.accessibilityLabel(L("\(pin.name) sekmesini sabitle"))
        }
    }
}
