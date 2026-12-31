import SwiftUI

// MARK: Today: calendar and timer

struct TodayTab: View {
    let model: NotchModel
    @ObservedObject private var agenda = Agenda.shared
    var body: some View {
        HStack(spacing: 10) {
            Module(padding: 14) { calendar }
            TimerCard().frame(width: 236)
        }
    }

    private var calendar: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Date.now, format: .dateTime.weekday(.wide)).font(.callout.weight(.semibold)).foregroundStyle(Theme.danger)
                Text(Date.now, format: .dateTime.day()).font(.system(size: 44, weight: .regular)).monospacedDigit()
                Text(Date.now, format: .dateTime.month(.wide)).font(.callout).foregroundStyle(Theme.secondary)
            }
            .fixedSize()
            switch agenda.access {
            case .granted where agenda.items.isEmpty:
                note("Bugün etkinlik yok", nil)
            case .granted:
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        // What is next comes first; what is over is only counted.
                        ForEach(agenda.upcoming) { EventRow(item: $0, next: $0 == agenda.next, model: model) }
                        if agenda.finished > 0 { Text(agenda.upcoming.isEmpty ? "Bugünkü etkinlikler bitti" : "\(agenda.finished) etkinlik bitti").font(.callout).foregroundStyle(Theme.secondary).padding(.top, 2) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 14)
                }
                .modifier(FadingScroll())
            case .unknown, .denied:
                note("Etkinliklerin burada görünsün", agenda.access == .denied ? "Takvim izni kapalı." : "Toplantılara buradan katılabilirsin.") {
                    Button(agenda.access == .denied ? "Ayarları Aç" : "Takvimi Bağla") { agenda.connect() }.buttonStyle(PillButton(prominent: true))
                }
            }
        }
    }

    private func note<B: View>(_ title: String, _ detail: String?, @ViewBuilder _ b: () -> B = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            if let detail { Text(detail).font(.callout).foregroundStyle(Theme.secondary) }
            b().padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private struct EventRow: View {
        let item: Agenda.Item
        let next: Bool
        let model: NotchModel
        var body: some View {
            HStack(spacing: 8) {
                Capsule().fill(item.color).frame(width: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                    Text(when)
                        .font(.subheadline).monospacedDigit().foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 4)
                if let u = item.join, item.end > .now {
                    Button("Katıl") { NSWorkspace.shared.open(u); model.dismiss() }.buttonStyle(PillButton(prominent: item.start.timeIntervalSinceNow < 900))
                }
            }
            .frame(height: 34).contentShape(Rectangle())
            .onTapGesture { NSWorkspace.shared.open(URL(string: "ical://")!); model.dismiss() }
            .help(item.title)
            .accessibilityElement(children: .combine)
        }
        private var when: String {
            if item.allDay { return "Tüm gün" }
            let t = "\(item.start.formatted(date: .omitted, time: .shortened)) - \(item.end.formatted(date: .omitted, time: .shortened))"
            guard next else { return t }
            let m = Int((item.start.timeIntervalSinceNow / 60).rounded(.up))
            return m <= 0 ? "Şimdi · \(t)" : m < 60 ? "\(m) dk sonra · \(t)" : t
        }
    }
}

private struct TimerCard: View {
    @ObservedObject private var c = Countdown.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var custom: String?
    @FocusState private var typing: Bool
    var body: some View {
        Module(padding: 14) {
            ZStack {
                if c.active { running.transition(reduceMotion ? .opacity : .pop) } else { presets.transition(reduceMotion ? .opacity : .pop) }
            }
            .animation(reduceMotion ? Motion.calm : Motion.tab, value: c.active)
        }
    }
    private var presets: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Zamanlayıcı").font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                if custom == nil {
                    Button("Özel") { custom = ""; typing = true }.buttonStyle(.press).font(.callout.weight(.medium)).foregroundStyle(.orange).frame(height: 24)
                } else {
                    TextField("", text: Binding(get: { custom ?? "" }, set: { custom = String($0.filter(\.isNumber).prefix(3)) }))
                        .textFieldStyle(.plain).multilineTextAlignment(.trailing).focused($typing).frame(width: 34).onSubmit(startCustom).accessibilityLabel("Dakika")
                        .padding(.horizontal, 8).frame(height: 24).background(Capsule().fill(Theme.card))
                    Button { startCustom() } label: { Text("Başlat").font(.callout.weight(.semibold)).foregroundStyle(.orange).frame(height: 24) }.buttonStyle(.press)
                }
            }
            .frame(height: 16)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach([1, 5, 10, 15, 25, 45], id: \.self) { m in
                    Button { c.start(Double(m) * 60) } label: {
                        VStack(spacing: 0) {
                            Text("\(m)").font(.system(size: 20, weight: .medium, design: .rounded))
                            Text("dk").font(.subheadline).opacity(0.75)
                        }
                        .foregroundStyle(.orange).frame(maxWidth: .infinity).frame(height: 76)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.orange.opacity(0.18))).contentShape(Rectangle())
                    }
                    .buttonStyle(.press).accessibilityLabel("\(m) dakikalık zamanlayıcı başlat")
                }
            }
        }
    }
    private func startCustom() { if let m = Int(custom ?? ""), m > 0 { c.start(Double(m) * 60) }; custom = nil }
    private var running: some View {
        VStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: c.running ? 1 : 3600)) { ctx in
                ZStack {
                    Circle().stroke(Color.orange.opacity(0.22), lineWidth: 7)
                    Circle().trim(from: 0, to: c.fraction(at: ctx.date)).stroke(.orange, style: .init(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .linear(duration: 1), value: ctx.date)
                    Text(clock(c.left(at: ctx.date).rounded(.up))).font(.system(size: 28, weight: .medium, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true)).animation(reduceMotion ? nil : .snappy, value: ctx.date)
                }
                .accessibilityElement().accessibilityLabel("Kalan süre").accessibilityValue(clock(c.left(at: ctx.date)))
            }
            .frame(width: 126, height: 126)
            HStack(spacing: 10) {
                IconButton(icon: "xmark", label: "İptal et", active: true, size: 38, glyph: 14) { c.cancel() }
                IconButton(icon: c.running ? "pause.fill" : "play.fill", label: c.running ? "Duraklat" : "Sürdür", active: true, size: 38, glyph: 15) { c.running ? c.pause() : c.resume() }
                Button("+5 dk") { c.add(300) }.buttonStyle(PillButton())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Shelf

struct ShelfTab: View {
    let model: NotchModel
    @ObservedObject private var shelf = Shelf.shared
    @ObservedObject private var downloads = Downloads.shared
    @AppStorage("shelfShowsDownloads") private var showDownloads = false
    @State private var targeted = false
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Choice(options: [(shelf.files.isEmpty ? "Raf" : "Raf \(shelf.files.count)", false), ("İndirilenler", true)], value: $showDownloads).padding(2).background(Capsule().fill(Theme.card))
                Spacer()
                if showDownloads {
                    if downloads.state == .ready { Button("Klasörü Aç") { NSWorkspace.shared.open(Downloads.folder); model.dismiss() }.buttonStyle(PillButton()) }
                } else if !shelf.files.isEmpty {
                    Button { shelf.airDrop(shelf.files); model.dismiss() } label: { HStack(spacing: 5) { if let i = NSSharingService(named: .sendViaAirDrop)?.image { Image(nsImage: i).resizable().frame(width: 16, height: 16) }; Text("AirDrop") } }.buttonStyle(PillButton())
                    Button("Rafı Boşalt") { shelf.clear() }.buttonStyle(PillButton()).help("Dosyalar silinmez, yalnızca raftan kalkar")
                }
            }
            .frame(height: 28)
            if showDownloads { recent } else { parked }
        }
        .animation(Motion.tab, value: shelf.files)
        .animation(Motion.tab, value: downloads.files)
        .animation(Motion.tab, value: showDownloads)
        .animation(Motion.quick, value: targeted)
        .onDrop(of: [.fileURL, .url], isTargeted: $targeted) { _ in showDownloads = false; return DragFiles.drop(at: nil) }
        .onAppear { if model.receiving { showDownloads = false }; shelf.prune(); if showDownloads { downloads.watch() } }
        .onChange(of: showDownloads) { if showDownloads { downloads.watch() } else { downloads.rest() } }
        .onDisappear { downloads.rest() }
    }
    @ViewBuilder private var parked: some View {
        if shelf.files.isEmpty {
            Empty(icon: "tray.and.arrow.down", title: targeted ? "Bırak, dursun" : "Dosyaları buraya bırak", detail: "Dosyayı çentiğe sürükle, pencere değiştir, sonra istediğin yere geri sürükle.\nAsılları yerinde kalır.")
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(style: .init(lineWidth: 1.5, dash: [6, 5])).foregroundStyle(targeted ? Color.accentColor : .white.opacity(0.22)))
        } else {
            row(shelf.files, false).background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2).opacity(targeted ? 1 : 0))
        }
    }
    @ViewBuilder private var recent: some View {
        switch downloads.state {
        case .unasked:
            Empty(icon: "arrow.down.circle", title: "Son indirdiklerin elinin altında", detail: "İnen dosyayı klasör açmadan sürükleyip bırakırsın.\nmacOS, İndirilenler klasörü için bir kez izin ister.") { Button("Göster") { downloads.connect() }.buttonStyle(PillButton(prominent: true)) }
        case .denied:
            Empty(icon: "hand.raised", title: "İndirilenler klasörü kapalı", detail: "Dosyalar ve Klasörler'de Uyy Çentuğum! için İndirilenler'i aç.") { Button("Ayarları Aç") { Downloads.openPermission(); model.dismiss() }.buttonStyle(PillButton(prominent: true)) }
        case .ready:
            if downloads.files.isEmpty { Empty(icon: "arrow.down.circle", title: "İndirilenler boş", detail: "Yeni inen dosyalar burada belirir.") } else { row(downloads.files, true) }
        }
    }
    private func row(_ files: [URL], _ download: Bool) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) { ForEach(files, id: \.self) { ShelfItem(url: $0, download: download, model: model).transition(.pop) } }.frame(maxHeight: .infinity)
        }
        .scrollIndicators(.never)
    }
}

private struct ShelfItem: View {
    let url: URL
    let download: Bool
    let model: NotchModel
    @ObservedObject private var shelf = Shelf.shared
    @State private var hover = false
    var body: some View {
        Button { NSWorkspace.shared.open(url); model.dismiss() } label: {
            VStack(spacing: 8) {
                Image(nsImage: shelf.thumbs[url] ?? NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous)).frame(width: 104, height: 92)
                Text(FileManager.default.displayName(atPath: url.path)).font(.callout).lineLimit(1).truncationMode(.middle).frame(height: 18)
            }
            .padding(10).frame(width: 128, height: 156)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hover ? Theme.cardHover : Theme.card)).contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .overlay(alignment: .topTrailing) { if hover { IconButton(icon: download ? "tray.and.arrow.down" : "xmark", label: download ? "Rafa koy" : "Raftan kaldır", active: true, size: 24, glyph: 10) { act() }.background(Circle().fill(.black.opacity(0.7))).padding(5) } }
        .onHover { hover = $0 }
        .animation(Motion.quick, value: hover)
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help(url.path)
        .accessibilityAction(named: download ? "Rafa koy" : "Raftan kaldır") { act() }
        .contextMenu {
            Button("Aç") { NSWorkspace.shared.open(url); model.dismiss() }
            Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting([url]); model.dismiss() }
            Button("AirDrop ile Gönder") { shelf.airDrop([url]); model.dismiss() }
            Button("Kopyala") { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([url as NSURL]) }
            Divider()
            Button(download ? "Rafa Koy" : "Raftan Kaldır") { act() }
        }
        .onAppear { shelf.loadThumb(url) }
    }
    private func act() {
        if download { shelf.add([url]); Haptic.tap(); Activities.shared.show(.message(icon: "tray.and.arrow.down.fill", text: "Rafa eklendi"), for: 1.4) } else { shelf.remove(url) }
    }
}
