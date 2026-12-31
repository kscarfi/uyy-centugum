import SwiftUI

enum Theme {
    static let secondary = Color.white.opacity(0.74)
    static let card = Color.white.opacity(0.10)
    static let cardHover = Color.white.opacity(0.16)
    static let radius: CGFloat = 16 // concentric: panel corner minus margin
    static let panelRadius: CGFloat = 32
    static let warn = Color.orange
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.40)
}

enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    #if DEV
    static var slow = 1.0 // to look at an animation frame by frame
    #else
    private static let slow = 1.0
    #endif
    private static func unless(_ a: Animation) -> Animation { reduced ? calm : a }
    static var open: Animation { unless(.spring(duration: 0.46 * slow, bounce: 0.24)) }
    static var close: Animation { unless(.spring(duration: 0.4 * slow, bounce: 0)) }
    static var tab: Animation { unless(.spring(duration: 0.38, bounce: 0.14)) }
    static var quick: Animation { unless(.snappy(duration: 0.2)) }
    static var press: Animation { unless(.spring(duration: 0.25, bounce: 0.4)) }
    static let calm = Animation.easeOut(duration: 0.15) // when Reduce Motion is on
}

/// Black shape hanging from the screen edge: small flares on top, continuous corners below.
struct NotchShape: Shape {
    var top: CGFloat, bottom: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        let b = min(bottom, r.height / 2, r.width / 2)
        var p = Path(roundedRect: CGRect(x: r.minX, y: r.minY - b * 2, width: r.width, height: r.height + b * 2), cornerRadius: b, style: .continuous)
        guard top > 0 else { return p }
        for (x, s) in [(r.minX, CGFloat(-1)), (r.maxX, 1)] {
            // Both flares run the same way round as the body and overlap it, so no seam shows.
            let outer = CGPoint(x: x + s * top, y: r.minY), low = CGPoint(x: x, y: r.minY + top), bend = CGPoint(x: x, y: r.minY)
            let inTop = CGPoint(x: x - s * 2, y: r.minY), inLow = CGPoint(x: x - s * 2, y: r.minY + top)
            if s > 0 { p.move(to: inTop); p.addLine(to: outer); p.addQuadCurve(to: low, control: bend); p.addLine(to: inLow) }
            else { p.move(to: outer); p.addLine(to: inTop); p.addLine(to: inLow); p.addLine(to: low); p.addQuadCurve(to: outer, control: bend) }
            p.closeSubpath()
        }
        return p
    }
}

/// Content that sharpens into place, like the Dynamic Island's.
private struct Focus: ViewModifier {
    let blur: CGFloat, scale: CGFloat, opacity: Double, x: CGFloat
    var anchor = UnitPoint.top
    func body(content: Content) -> some View { content.scaleEffect(scale, anchor: anchor).offset(x: x).blur(radius: blur).opacity(opacity) }
}
/// The way out. It runs on the same spring as the black shape and always has the shape's width,
/// so the panel is drawn into the notch in one piece, and is gone before it gets too small to read.
private struct Gather: ViewModifier, Animatable {
    var done: CGFloat
    let to: CGFloat
    var animatableData: CGFloat { get { done } set { done = newValue } }
    func body(content: Content) -> some View {
        let p = min(1, max(0, done)), gone = min(1, p / 0.7)
        content.scaleEffect(1 + (to - 1) * p, anchor: .top).blur(radius: 7 * gone).opacity(1 - gone * gone)
    }
}
extension AnyTransition {
    static let island = AnyTransition.asymmetric(
        insertion: .modifier(active: Focus(blur: 14, scale: 0.86, opacity: 0, x: 0), identity: Focus(blur: 0, scale: 1, opacity: 1, x: 0)).animation(.spring(duration: 0.34, bounce: 0).delay(0.1)), // after the panel has faded
        removal: .modifier(active: Gather(done: 1, to: 0.9), identity: Gather(done: 0, to: 0.9)))
    /// Leaving a panel of this width for a notch of that width.
    static func gather(from: CGFloat, to: CGFloat) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: Focus(blur: 14, scale: 0.86, opacity: 0, x: 0), identity: Focus(blur: 0, scale: 1, opacity: 1, x: 0)),
                    removal: .modifier(active: Gather(done: 1, to: to / from), identity: Gather(done: 0, to: to / from)))
    }
    static func slide(_ d: CGFloat) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: Focus(blur: 8, scale: 0.97, opacity: 0, x: 46 * d, anchor: .center), identity: Focus(blur: 0, scale: 1, opacity: 1, x: 0, anchor: .center)),
                    removal: .modifier(active: Focus(blur: 8, scale: 0.97, opacity: 0, x: -46 * d, anchor: .center), identity: Focus(blur: 0, scale: 1, opacity: 1, x: 0, anchor: .center)).animation(.easeOut(duration: 0.16)))
    }
    static var pop: AnyTransition { Motion.reduced ? .opacity : grow }
    private static let grow = AnyTransition.modifier(active: Focus(blur: 4, scale: 0.6, opacity: 0, x: 0, anchor: .center), identity: Focus(blur: 0, scale: 1, opacity: 1, x: 0, anchor: .center))
}

struct NotchView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var media = Media.shared
    @ObservedObject private var news = Activities.shared
    @ObservedObject private var countdown = Countdown.shared
    @ObservedObject private var meetings = Meetings.shared
    @ObservedObject private var queue = PasteQueue.shared
    @ObservedObject private var recorder = Recorder.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var live: Closed.Kind? {
        if let a = news.current { return .news(a) }
        if let s = recorder.since { return .recording(s) }
        if queue.active { return .queue(queue.items.count) }
        guard settings.showWings else { return nil }
        if let p = meetings.phase { return .meeting(p) }
        if countdown.active { return .timer }
        guard model.hasNotch else { return nil }
        return media.track?.playing == true ? .music : nil
    }
    private var wave: Bool { if LaunchGuard.shared.safe { return false }; switch live { case .music, .news(.track): true; default: false } }
    private var bar: CGFloat { model.hasNotch ? model.closedSize.height : 30 }
    private var size: CGSize {
        if model.open { return CGSize(width: Metrics.width, height: Metrics.height(model, dock: settings.showDock)) }
        if model.peek { return CGSize(width: Metrics.peek.width, height: Metrics.peek.height + (model.hasNotch ? model.closedSize.height : 0)) }
        var s = model.closedSize
        if let live {
            s.height = bar
            s.width = model.hasNotch ? s.width + live.wing * 2 : max(live.wing * 2, 116)
            if case .news(let a) = live { s.height += a.drop; if a.drop > 0 { s.width = max(s.width, 320) } }
        }
        if model.hinting { s.width += 14; s.height += 5 }
        return s
    }
    private var corner: CGFloat {
        if model.open { return Theme.panelRadius }
        if model.peek { return 26 }
        if case .news(let a)? = live, a.drop > 0 { return 22 }
        return model.hasNotch || live != nil ? 11 : 3
    }

    var body: some View {
        let shape = NotchShape(top: model.open ? 10 : model.hasNotch || live != nil ? 6 : 0, bottom: corner)
        ZStack(alignment: .top) {
            shape.fill(.black).shadow(color: .black.opacity(model.open ? 0.5 : 0), radius: 18, y: 8)
            // A real container, not a Group: what is leaving keeps its last size, so the
            // clip that follows the shape has to belong to something that stays.
            ZStack(alignment: .top) {
            if model.open {
                Panel(model: model)
                    .frame(width: Metrics.width, height: size.height, alignment: .top)
                    .transition(reduceMotion ? .opacity : .gather(from: Metrics.width, to: model.closedSize.width))
            } else if model.peek {
                Peek(model: model).frame(width: Metrics.peek.width, height: size.height, alignment: .bottom).transition(reduceMotion ? .opacity : .gather(from: Metrics.peek.width, to: model.closedSize.width))
            } else if let live {
                Closed(kind: live, bar: bar, notch: model.closedSize.width, artwork: media.artwork)
                    .transition(reduceMotion ? .opacity : .island)
            }
            }
            // Nothing shows outside the black shape while it grows or draws in.
            .frame(width: size.width, height: size.height, alignment: .top).clipShape(shape)
            // Outside that clip: the wave is drawn by the system, and a clip or blur around it can freeze it.
            if !model.open, !model.peek, wave {
                Equalizer().frame(width: 18, height: 14).padding(.trailing, 11).frame(width: size.width, height: bar, alignment: .trailing)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.2)), removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(RoomForShadow(room: model.open ? Metrics.shadow : 0))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? Motion.calm : model.open ? Motion.open : Motion.close, value: model.open)
        .animation(reduceMotion ? Motion.calm : model.peek ? Motion.open : Motion.close, value: model.peek)
        .animation(reduceMotion ? Motion.calm : .spring(duration: 0.3, bounce: 0.4), value: model.hinting)
        .animation(reduceMotion ? Motion.calm : Motion.open, value: live)
        .animation(reduceMotion ? Motion.calm : Motion.close, value: settings.showDock)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}

private struct RoomForShadow: Shape {
    /// Shrinks with the panel, so the shadow fades instead of being cut off.
    var room: CGFloat
    var animatableData: CGFloat { get { room } set { room = newValue } }
    func path(in r: CGRect) -> Path { Path(CGRect(x: r.minX - Metrics.shadow, y: r.minY, width: r.width + Metrics.shadow * 2, height: r.height + max(0, room))) }
}

// MARK: Closed notch

private struct Closed: View {
    enum Kind: Equatable {
        case music, timer, news(Activity), meeting(Meetings.Phase), queue(Int), recording(Date)
        var wing: CGFloat {
            switch self {
            case .music: 38
            case .timer, .meeting, .recording: 72
            case .queue: 38
            case .news(.power), .news(.level): 66
            case .news: 38
            }
        }
    }
    let kind: Kind, bar: CGFloat, notch: CGFloat
    let artwork: NSImage?
    @ObservedObject private var countdown = Countdown.shared
    @ObservedObject private var system = SystemControls.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) { leading; Spacer(minLength: 0); trailing }.padding(.horizontal, 11).frame(height: bar)
            below
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var leading: some View {
        switch kind {
        case .music, .news(.track): Artwork(image: artwork, size: 21, radius: 5.5)
        case .meeting(.soon(let i, _)): Image(systemName: "video.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(i.color).accessibilityLabel(i.title)
        case .meeting(.call): Image(systemName: system.micMuted == true ? "mic.slash.fill" : "mic.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(system.micMuted == true ? Theme.danger : .green)
                .contentTransition(.symbolEffect(.replace)).accessibilityLabel(system.micMuted == true ? L("Mikrofon kapalı") : L("Mikrofon açık"))
        case .queue: Image(systemName: "list.number").font(.system(size: 13, weight: .semibold)).foregroundStyle(.yellow).accessibilityLabel(L("Sıralı yapıştırma"))
        case .recording: Circle().fill(.red).frame(width: 10, height: 10).accessibilityLabel(L("Ekran kaydediliyor"))
        case .news(.level(let icon, let v)): Image(systemName: icon, variableValue: v).font(.system(size: 13, weight: .semibold))
        case .news(.shot(let i)):
            if let i { Image(nsImage: i).resizable().aspectRatio(contentMode: .fill).frame(width: 26, height: 20).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous)) } else { Image(systemName: "photo") }
        case .news(.device(let n)):
            Image(systemName: n.icon).font(.system(size: 14, weight: .semibold)).symbolRenderingMode(.hierarchical).foregroundStyle(n.on ? .white : Theme.secondary)
        case .timer: Image(systemName: "timer").font(.system(size: 14, weight: .semibold)).foregroundStyle(.orange)
        case .news(.power(let l, let c)):
            Image(systemName: c ? "bolt.fill" : l <= 20 ? "battery.25percent" : "battery.75percent").font(.system(size: 13, weight: .semibold)).foregroundStyle(c ? .green : l <= 20 ? Theme.danger : .white)
        default: EmptyView()
        }
    }
    @ViewBuilder private var trailing: some View {
        switch kind {
        case .music, .news(.track): Color.clear.frame(width: 18, height: 14) // the wave is drawn by NotchView
        case .timer:
            Group {
                if let end = countdown.end { Text(timerInterval: Date.now...max(end, .now), countsDown: true) } else { Text(clock(countdown.remaining ?? 0)) }
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.orange).frame(width: 60, alignment: .trailing).multilineTextAlignment(.trailing)
        case .meeting(.soon(let i, let started)):
            Group { if started { Text(L("Şimdi")) } else { Text(timerInterval: Date.now...max(i.start, .now), countsDown: true) } }
                .font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().frame(width: 60, alignment: .trailing).multilineTextAlignment(.trailing)
        case .meeting(.call(let i)):
            Text(timerInterval: Date.now...max(i.end, .now), countsDown: true).font(.system(size: 13, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(Theme.secondary).frame(width: 60, alignment: .trailing).multilineTextAlignment(.trailing)
        case .recording(let s): Text(timerInterval: s...Date.distantFuture, countsDown: false).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.red).frame(width: 60, alignment: .trailing).multilineTextAlignment(.trailing)
        case .queue(let n): Text("\(n)").font(.system(size: 13, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.yellow).contentTransition(.numericText())
        case .news(.level(_, let v)): Text(L("%\(Int((v * 100).rounded()))")).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
        case .news(.device(let n)):
            if let b = n.battery, n.on { Text(L("%\(b)")).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(b <= 20 ? Theme.danger : .green) }
            else { Image(systemName: n.on ? "checkmark.circle.fill" : "minus.circle.fill").font(.system(size: 14, weight: .semibold)).symbolRenderingMode(.hierarchical).foregroundStyle(n.on ? .green : Theme.secondary) }
        case .news(.shot): Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
        case .news(.power(let l, let c)):
            Text(L("%\(l)")).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(c ? .green : l <= 20 ? Theme.danger : .white)
        default: EmptyView()
        }
    }
    @ViewBuilder private var below: some View {
        switch kind {
        case .news(.track(let title, let artist)):
            HStack(spacing: 6) { Text(title).fontWeight(.semibold); if !artist.isEmpty { Text(artist).foregroundStyle(Theme.secondary) } }
                .font(.callout).lineLimit(1).padding(.horizontal, 18).frame(height: 24)
        case .news(.message(let icon, let text)):
            Notice(icon: icon, text: text).padding(.horizontal, 14).frame(height: 22)
        case .news(.device(let n)):
            HStack(spacing: 5) { Text(n.name).fontWeight(.semibold).truncationMode(.middle); Text(n.words).foregroundStyle(Theme.secondary).layoutPriority(1) }
                .font(.callout).lineLimit(1).padding(.horizontal, 18).frame(height: 22)
        case .news(.level(_, let v)): LevelBar(value: v).frame(width: 250, height: 5).frame(height: 16)
        case .news(.shot): Text(L("Ekran görüntüsü Rafta")).font(.callout.weight(.medium)).lineLimit(1).frame(height: 22)
        case .news(.timerDone):
            Label(L("Süre doldu"), systemImage: "bell.fill").font(.title3.weight(.semibold)).foregroundStyle(.orange).frame(height: 32)
        default: EmptyView()
        }
    }
}

/// One line of news with its symbol.
struct Notice: View {
    let icon: String, text: String
    var body: some View {
        Label { Text(text) } icon: { Glyph(icon, size: 13).foregroundStyle(Brand(rawValue: icon)?.tint ?? .white) }
            .labelStyle(TightLabel(spacing: 6)).font(.callout.weight(.medium)).lineLimit(1)
    }
}

struct LevelBar: View {
    let value: Double
    var body: some View {
        GeometryReader { g in Capsule().fill(.white.opacity(0.22)).overlay(alignment: .leading) { Capsule().fill(.white).frame(width: max(g.size.height, g.size.width * value)) } }
            .animation(.smooth(duration: 0.12), value: value)
    }
}

/// The small card: just enough to act on a meeting or a song. Clicking it opens everything.
private struct Peek: View {
    @ObservedObject var model: NotchModel
    @ObservedObject private var media = Media.shared
    @ObservedObject private var meetings = Meetings.shared
    @ObservedObject private var system = SystemControls.shared
    @ObservedObject private var ask = UpdateAsk.shared
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var recorder = Recorder.shared
    var body: some View {
        HStack(spacing: 12) {
            if let r = ask.shown { update(r) } else if let s = recorder.since { recording(s) } else if let p = meetings.phase { meeting(p) } else if let t = media.track { song(t) }
        }
        .padding(.horizontal, 16).frame(height: Metrics.peek.height)
        .background(Color.black.opacity(0.001).onTapGesture { model.expand() })
    }
    /// "Do you want to update?", then the progress in the same place.
    @ViewBuilder private func update(_ r: Updates.Release) -> some View {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 46, height: 46).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
            Text(L("\(r.version) sürümü hazır")).font(.body.weight(.semibold)).lineLimit(1)
            Group {
                switch updates.state {
                case .downloading(_, let p): Text(L("İndiriliyor, %\(Int(p * 100))")).monospacedDigit()
                case .installing: Text(L("Kuruluyor, Çentuğum yeniden açılacak"))
                case .failed(let why): Text(why)
                default: Text(L("Şimdi güncellemek ister misin?"))
                }
            }
            .font(.callout).foregroundStyle(Theme.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        switch updates.state {
        case .downloading, .installing: ProgressView().controlSize(.small)
        case .failed: Button(L("Kapat")) { model.close() }.buttonStyle(PillButton())
        default:
            Button(L("Sonra")) { model.close() }.buttonStyle(PillButton())
            Button(L("Güncelle")) { updates.install() }.buttonStyle(PillButton(prominent: true))
        }
    }
    @ViewBuilder private func recording(_ s: Date) -> some View {
        Circle().fill(.red).frame(width: 14, height: 14).padding(.leading, 4).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
            Text(L("Ekran kaydediliyor")).font(.body.weight(.semibold))
            Text(timerInterval: s...Date.distantFuture, countsDown: false).font(.callout).monospacedDigit().foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Button(L("Kaydı Bitir")) { recorder.stop(); model.close() }.buttonStyle(PillButton(prominent: true))
    }
    private func words(_ a: String, _ b: String) -> some View {
        Button { model.expand() } label: {
            VStack(alignment: .leading, spacing: 2) { Text(a).font(.body.weight(.semibold)).lineLimit(1); Text(b).font(.callout).foregroundStyle(Theme.secondary).lineLimit(1).monospacedDigit() }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint(L("Paneli açar"))
    }
    @ViewBuilder private func meeting(_ p: Meetings.Phase) -> some View {
        let i = p.item, call = { if case .call = p { true } else { false } }()
        Capsule().fill(i.color).frame(width: 4, height: 38)
        words(i.title, "\(i.start.formatted(date: .omitted, time: .shortened)) - \(i.end.formatted(date: .omitted, time: .shortened))")
        if !call { IconButton(icon: "web.camera", label: L("Aynaya bak"), active: true, size: 34, glyph: 14) { model.expand(); model.adding = .mirror } }
        if let m = system.micMuted { IconButton(icon: m ? "mic.slash.fill" : "mic.fill", label: m ? L("Mikrofonu aç") : L("Mikrofonu kapat"), active: true, size: 34, glyph: 14) { system.toggleMic() } }
        if let u = i.join, !call { Button(L("Katıl")) { NSWorkspace.shared.open(u); model.close() }.buttonStyle(PillButton(prominent: true)) }
    }
    @ViewBuilder private func song(_ t: Media.Track) -> some View {
        Artwork(image: media.artwork, size: 50, radius: 11)
        words(t.title, t.artist.isEmpty ? media.playerName ?? "" : t.artist)
        HStack(spacing: 2) {
            IconButton(icon: "backward.fill", label: L("Önceki"), active: true, size: 34, glyph: 14) { media.previous() }
            IconButton(icon: t.playing ? "pause.fill" : "play.fill", label: t.playing ? L("Duraklat") : L("Çal"), active: true, size: 38, glyph: 19) { media.toggle() }
            IconButton(icon: "forward.fill", label: L("Sonraki"), active: true, size: 34, glyph: 14) { media.next() }
        }
    }
}

/// Moves on the window server, so it costs this app no processor time.
struct Equalizer: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Bars() }
    func updateNSView(_ v: NSView, context: Context) { (v as? Bars)?.play() }
    final class Bars: NSView {
        private var bars: [CALayer] = []
        private var seen: NSObjectProtocol?
        init() { super.init(frame: .zero); wantsLayer = true; setAccessibilityElement(false) }
        required init?(coder: NSCoder) { nil }
        deinit { if let seen { NotificationCenter.default.removeObserver(seen) } }
        override func layout() {
            super.layout()
            guard let layer, bars.isEmpty, bounds.width > 0 else { return }
            for i in 0..<4 {
                let b = CALayer()
                b.backgroundColor = NSColor.white.withAlphaComponent(0.8).cgColor
                b.cornerRadius = 1.25
                b.bounds = CGRect(x: 0, y: 0, width: 2.5, height: bounds.height)
                b.position = CGPoint(x: bounds.width / 2 + (CGFloat(i) - 1.5) * 4.5, y: bounds.midY)
                b.transform = CATransform3DMakeScale(1, 0.45, 1)
                layer.addSublayer(b)
                bars.append(b)
            }
            play()
        }
        /// Anything that can stop a layer (another window, a hidden screen, sleep) leads back here.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let seen { NotificationCenter.default.removeObserver(seen) }
            seen = window.map { NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: $0, queue: .main) { [weak self] _ in self?.play() } }
            play()
        }
        /// Where the bars are on screen right now.
        var heights: [CGFloat] { bars.compactMap { $0.presentation()?.transform.m22 } }
        var playing: Bool { !bars.isEmpty && bars.allSatisfy { $0.animation(forKey: "level") != nil } }
        /// A plain Foundation array. A constant Swift array is only turned into one while the system
        /// draws, and in optimized builds that crashed the app on some Macs (2.5).
        private static func level(_ i: Int) -> NSArray {
            let all = NSMutableArray()
            func add(_ v: Double...) { for x in v { all.add(NSNumber(value: x)) } }
            switch i {
            case 0: add(0.3, 0.9, 0.45, 1, 0.3)
            case 1: add(0.8, 0.35, 1, 0.5, 0.8)
            case 2: add(0.45, 1, 0.3, 0.75, 0.45)
            default: add(0.7, 0.3, 0.85, 0.4, 0.7)
            }
            return all
        }
        func play() {
            guard window != nil else { return }
            for (i, b) in bars.enumerated() where b.animation(forKey: "level") == nil {
                let a = CAKeyframeAnimation(keyPath: "transform.scale.y")
                a.setValue(Self.level(i), forKey: "values")
                a.duration = [1.1, 0.95, 1.25, 1.05][i]
                a.calculationMode = .cubic
                a.repeatCount = .infinity
                a.isRemovedOnCompletion = false
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                b.add(a, forKey: "level")
            }
        }
    }
}

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else { ZStack { Theme.card; Image(systemName: "music.note").font(.system(size: size * 0.38)).foregroundStyle(Theme.secondary) } }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: Open panel

private struct Panel: View {
    @ObservedObject var model: NotchModel
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var undo = UndoOffer.shared
    @ObservedObject private var news = Activities.shared
    @State private var targeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tab: Tab? { settings.visibleTabs.contains(settings.lastTab) ? settings.lastTab : settings.visibleTabs.first }

    var body: some View {
        VStack(spacing: 0) {
            Header(model: model).padding(.horizontal, 6).frame(height: Metrics.header(model))
            if settings.toured {
                HStack(spacing: 6) {
                    TabBar(model: model, selected: model.adding == nil ? tab : nil, highlight: targeted && DragFiles.forShelf ? .shelf : nil)
                    Tools(model: model)
                }
                .frame(height: Metrics.tabs).padding(.top, 6)
                ZStack {
                    if model.receiving, DragFiles.forShelf { DropTargets(model: model).transition(.opacity) }
                    else if let adding = model.adding { screen(adding).id(adding).transition(reduceMotion ? .opacity : .slide(1)) }
                    else { page.id(tab).transition(reduceMotion ? .opacity : .slide(settings.direction)) }
                }
                .frame(maxWidth: .infinity)
                .frame(height: Metrics.content)
                .padding(.top, 12)
                .animation(reduceMotion ? Motion.calm : Motion.tab, value: tab)
                .animation(reduceMotion ? Motion.calm : Motion.tab, value: model.adding)
                .animation(Motion.quick, value: model.receiving)
                .overlay(alignment: .bottom) {
                    if case .level(let icon, let v)? = news.current {
                        HStack(spacing: 10) { Image(systemName: icon, variableValue: v).frame(width: 20); LevelBar(value: v).frame(width: 170, height: 5); Text(L("%\(Int((v * 100).rounded()))")).monospacedDigit().frame(width: 42, alignment: .trailing) }
                            .font(.callout.weight(.semibold)).padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(Color(white: 0.22))).overlay(Capsule().strokeBorder(.white.opacity(0.14)))
                            .shadow(color: .black.opacity(0.5), radius: 10, y: 3).padding(.bottom, 6).transition(.pop)
                    } else if case .device(let n)? = news.current {
                        HStack(spacing: 7) { Image(systemName: n.icon).symbolRenderingMode(.hierarchical); Text(n.name).fontWeight(.semibold); Text(n.words).foregroundStyle(Theme.secondary) }
                            .font(.callout).lineLimit(1).modifier(Toast())
                    } else if case .message(let i, let t)? = news.current {
                        Notice(icon: i, text: t).modifier(Toast())
                    } else if let u = undo.current {
                        HStack(spacing: 10) {
                            Text(u.text).font(.callout.weight(.medium)).lineLimit(1)
                            Button(L("Geri Al")) { undo.perform() }.buttonStyle(.plain).font(.callout.weight(.semibold)).foregroundStyle(.yellow)
                        }
                        .padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(Color(white: 0.22))).overlay(Capsule().strokeBorder(.white.opacity(0.14)))
                        .shadow(color: .black.opacity(0.5), radius: 10, y: 3).padding(.bottom, 6).transition(.pop)
                    }
                }
                .animation(Motion.tab, value: undo.current?.id)
                .animation(Motion.tab, value: news.current)
                if settings.showDock { DockStrip(model: model, highlight: targeted && DragFiles.forStrip).frame(height: Metrics.dock) }
            } else {
                TourView(model: model)
            }
        }
        .padding(.horizontal, Metrics.margin)
        .onDrop(of: [.fileURL, .url], isTargeted: $targeted) { _ in model.receiving = false; return DragFiles.drop(at: nil) }
    }

    @ViewBuilder private func screen(_ k: AddKind) -> some View {
        switch k {
        case .search: SearchPane(model: model)
        case .note: NotePane(model: model)
        case .snippet(let id): SnippetPane(id: id, model: model)
        case .space(let id): SpacePane(id: id, model: model)
        case .selection: SelectionPane(model: model)
        case .mirror: MirrorPane(model: model)
        default: AddPane(kind: k, model: model)
        }
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case .today: TodayTab(model: model)
        case .media: MediaTab(model: model)
        case .clipboard: ClipboardTab(model: model)
        case .shelf: ShelfTab(model: model)
        case .controls: ControlsTab(model: model)
        case .claude: ClaudeTab(model: model)
        case nil: Empty(icon: "square.dashed", title: L("Tüm sekmeler gizli"), detail: L("Ayarlar > Sekmeler bölümünden birini aç."))
        }
    }
}

/// A small capsule over the bottom of the panel.
private struct Toast: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(Color(white: 0.22))).overlay(Capsule().strokeBorder(.white.opacity(0.14)))
            .shadow(color: .black.opacity(0.5), radius: 10, y: 3).padding(.bottom, 6).transition(.pop)
    }
}

private struct Header: View {
    @ObservedObject var model: NotchModel
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var system = SystemControls.shared
    @ObservedObject private var claude = Claude.shared
    @ObservedObject private var agenda = Agenda.shared
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var permission = Permission.shared
    @ObservedObject private var guardian = LaunchGuard.shared
    @ObservedObject private var crash = CrashReport.shared

    var body: some View {
        HStack(spacing: 10) {
            if let b = system.battery {
                Label(L("%\(b.level)"), systemImage: b.charging ? "battery.100percent.bolt" : b.level > 85 ? "battery.100percent" : b.level > 60 ? "battery.75percent" : b.level > 20 ? "battery.50percent" : "battery.25percent")
                    .labelStyle(TightLabel())
                    .foregroundStyle(b.level <= 20 && !b.charging ? Theme.danger : Theme.secondary)
                    .accessibilityLabel(L("Pil yüzde \(b.level)\(b.charging ? L(", şarj oluyor") : "")"))
            }
            if let e = agenda.soon {
                Button { Settings.shared.lastTab = .today } label: {
                    HStack(spacing: 5) { Circle().fill(e.color).frame(width: 7, height: 7); Text("\(e.start.formatted(date: .omitted, time: .shortened)) \(e.title)").lineLimit(1) }
                        .frame(maxWidth: 140, maxHeight: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.press).foregroundStyle(Theme.secondary).help(e.title)
            }
            Spacer()
            if settings.toured { notice }
            if let l = claude.worst, l.percent >= 80, Settings.shared.lastTab != .claude {
                Button { Settings.shared.lastTab = .claude } label: {
                    // Loud until the user has seen it once, then only a quiet reminder.
                    HStack(spacing: 5) { Circle().fill(claude.known.contains(Claude.key(l)) ? Theme.secondary : l.percent >= 90 ? Theme.danger : Theme.warn).frame(width: 6, height: 6); Text(L("\(l.name) %\(l.percent)")) }
                        .foregroundStyle(Theme.secondary).frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.press).help(L("Claude kullanım limiti. Ayrıntıyı aç"))
            }
            if !settings.toured { IconButton(icon: "gearshape", label: L("Ayarlar")) { model.close(); SettingsWindow.show() } }
        }
        .font(.callout.weight(.medium))
        .monospacedDigit()
    }

    /// At most one thing that wants a click: the permission first, because things do not work without it.
    @ViewBuilder private var notice: some View {
        if guardian.safe {
            chip("shield.lefthalf.filled", L("Güvenli açılış"), Theme.warn) { model.close(); SettingsWindow.show(.general) }
                .help(L("Çentuğum iki kez üst üste açılamadı. Bazı özellikler kapalı, ayrıntı Ayarlar'da"))
        } else if crash.file != nil {
            HStack(spacing: 2) {
                chip("exclamationmark.bubble.fill", L("Çökme raporunu kopyala"), Theme.warn) { crash.copy() }.help(L("Çentuğum beklenmedik şekilde kapanmıştı. Raporu geliştiriciye gönderebilirsin"))
                IconButton(icon: "xmark", label: L("Raporu yok say"), size: 22, glyph: 9) { crash.dismiss() }
            }
        } else if permission.lost && !permission.waiting {
            chip("hand.raised.fill", L("İzni yenile"), Theme.warn) { model.close(); permission.request(open: true) }
                .help(L("macOS, güncellemeden sonra Erişilebilirlik iznini yeniden istiyor"))
        } else {
            switch updates.state {
            case .available(let r): chip("arrow.down.circle.fill", L("\(r.version) sürümünü kur"), .blue) { updates.install() }.help(L("İndirir, kurar ve Çentuğum'u yeniden açar"))
            case .downloading(_, let p): Text(L("İndiriliyor %\(Int(p * 100))")).foregroundStyle(Theme.secondary)
            case .installing: Text(L("Kuruluyor")).foregroundStyle(Theme.secondary)
            case .failed: chip("exclamationmark.triangle.fill", L("Güncellenemedi"), Theme.warn) { model.close(); SettingsWindow.show(.general) }
            default: EmptyView()
            }
        }
    }
    private func chip(_ icon: String, _ text: String, _ tint: Color, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 5) { Image(systemName: icon).foregroundStyle(tint); Text(text) }
                .padding(.horizontal, 9).frame(height: 22).background(Capsule().fill(Theme.card)).contentShape(Capsule())
        }
        .buttonStyle(.press)
    }
}

/// What works in every tab, next to the tabs.
private struct Tools: View {
    @ObservedObject var model: NotchModel
    var body: some View {
        HStack(spacing: 0) {
            IconButton(icon: "magnifyingglass", label: L("Ara (⌃⌥F)"), active: model.adding == .search, size: 27) { model.adding = model.adding == .search ? nil : .search }
            IconButton(icon: "square.and.pencil", label: L("Hızlı not (⌃⌥K)"), active: model.adding == .note, size: 27) { model.adding = model.adding == .note ? nil : .note }
            IconButton(icon: model.pinned ? "pin.fill" : "pin", label: model.pinned ? L("Sabitlemeyi kaldır") : L("Açık tut"), active: model.pinned, size: 27) { model.pinned.toggle() }
            IconButton(icon: "gearshape", label: L("Ayarlar (⌘,)"), size: 27) { model.close(); SettingsWindow.show() }
        }
    }
}

private struct TabBar: View {
    @ObservedObject var model: NotchModel
    let selected: Tab?
    let highlight: Tab?
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var shelf = Shelf.shared
    @Namespace private var ns
    @State private var over: Tab? // tab under a dragged file
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(settings.visibleTabs.enumerated()), id: \.element) { i, t in
                Button { model.adding = nil; settings.lastTab = t } label: {
                    Label { Text(t == .shelf && !shelf.files.isEmpty ? "\(t.title) \(shelf.files.count)" : t.title) } icon: { Glyph(t.icon, size: 12) }
                        .labelStyle(TightLabel(spacing: 5))
                        .symbolVariant(t == selected ? .fill : .none)
                        .symbolEffect(.bounce.up, options: .speed(1.4), value: reduceMotion ? false : t == selected)
                        .font(.callout.weight(t == selected ? .semibold : .medium))
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .foregroundStyle(t == selected ? .white : Theme.secondary)
                        .background {
                            if t == selected { Capsule().fill(Color.white.opacity(0.2)).matchedGeometryEffect(id: "tab", in: ns) }
                            if t == highlight || t == over { Capsule().fill(Color.accentColor.opacity(0.7)) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.press)
                .onHover { model.rest(on: t, $0) }
                .onDrop(of: [.fileURL, .url], delegate: SpringTab(over: $over, tab: t))
                .accessibilityAddTraits(t == selected ? .isSelected : [])
                .contextMenu {
                    Button(L("Sola Taşı")) { move(t, -1) }.disabled(i == 0)
                    Button(L("Sağa Taşı")) { move(t, 1) }.disabled(i == settings.visibleTabs.count - 1)
                    Button(L("Sekmeyi Gizle")) { if let k = settings.tabs.firstIndex(where: { $0.tab == t }) { settings.tabs[k].visible = false } }
                        .disabled(settings.visibleTabs.count == 1)
                    Divider()
                    Button(L("Sekmeleri Düzenle…")) { Notches.shared.closeAll(); SettingsWindow.show(.tabs) }
                }
            }
        }
        .padding(3)
        .background(Capsule().fill(Theme.card))
        .animation(reduceMotion ? nil : Motion.tab, value: selected)
        .animation(reduceMotion ? nil : Motion.tab, value: settings.tabs)
    }

    private func move(_ t: Tab, _ step: Int) {
        let vis = settings.visibleTabs
        guard let i = vis.firstIndex(of: t), vis.indices.contains(i + step),
              let a = settings.tabs.firstIndex(where: { $0.tab == t }), let b = settings.tabs.firstIndex(where: { $0.tab == vis[i + step] }) else { return }
        settings.tabs.swapAt(a, b)
    }
}

/// Holding a dragged file over a tab opens it, like folders in Finder.
struct SpringTab: DropDelegate {
    @Binding var over: Tab?
    let tab: Tab
    static let hold = 0.45
    func dropEntered(info: DropInfo) {
        over = tab
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hold) { if over == tab, Settings.shared.lastTab != tab { Settings.shared.lastTab = tab; Haptic.tap() } }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { .init(operation: DragFiles.forShelf || DragFiles.forStrip ? .copy : .cancel) }
    func dropExited(info: DropInfo) { if over == tab { over = nil } }
    func performDrop(info: DropInfo) -> Bool { over = nil; return DragFiles.drop(at: nil) }
}

// MARK: Shared pieces

struct TightLabel: LabelStyle {
    var spacing: CGFloat = 4
    func makeBody(configuration c: Configuration) -> some View { HStack(spacing: spacing) { c.icon; c.title } }
}

/// Gives under the finger, then springs back.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed && !reduceMotion ? 0.94 : 1).opacity(c.isPressed ? 0.8 : 1)
            .animation(Motion.press, value: c.isPressed)
    }
}
extension ButtonStyle where Self == PressStyle { static var press: PressStyle { .init() } }

struct IconButton: View {
    let icon: String
    let label: String
    var active = false
    var size: CGFloat = 28
    var glyph: CGFloat = 13
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: glyph, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(active || hover ? .white : Theme.secondary)
                .frame(width: size, height: size)
                .background(Circle().fill(hover ? Theme.cardHover : active ? Theme.card : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        .onHover { hover = $0 }
        .animation(Motion.quick, value: hover)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct PillButton: ButtonStyle {
    var prominent = false
    func makeBody(configuration c: Configuration) -> some View { Pill(c: c, prominent: prominent) }
    private struct Pill: View {
        let c: Configuration
        let prominent: Bool
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            c.label.font(.body.weight(.medium)).lineLimit(1).fixedSize()
                .padding(.horizontal, 14).frame(height: 28)
                .foregroundStyle(prominent ? .black : .white)
                .background(Capsule().fill(prominent ? Color.white.opacity(hover ? 1 : 0.92) : hover ? Theme.cardHover : Theme.card))
                .opacity(enabled ? 1 : 0.4)
                .scaleEffect(c.isPressed && !Motion.reduced ? 0.95 : 1)
                .contentShape(Capsule())
                .onHover { hover = $0 }
                .animation(Motion.press, value: c.isPressed)
        }
    }
}

struct Module<C: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: () -> C
    var body: some View {
        content().padding(padding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card))
    }
}

struct Empty<Action: View>: View {
    let icon: String, title: String, detail: String
    @ViewBuilder var action: () -> Action
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 26, weight: .regular)).symbolRenderingMode(.hierarchical).foregroundStyle(Theme.secondary).padding(.bottom, 5)
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            action().padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
extension Empty where Action == EmptyView {
    init(icon: String, title: String, detail: String) { self.init(icon: icon, title: title, detail: detail) { EmptyView() } }
}

/// Slider that jumps to where you press and thickens under the pointer.
struct BarSlider: View {
    let label: String
    let value: Double
    var height: CGFloat = 6
    var icon: String? // drawn inside, as in Control Center
    var spoken: String?
    var enabled = true
    var onEnd: ((Double) -> Void)?
    var onChange: (Double) -> Void
    @State private var drag: Double?
    @State private var hover = false
    @State private var target = ScrollTarget()

    var body: some View {
        GeometryReader { g in
            let v = min(1, max(0, drag ?? value))
            let grow: CGFloat = icon == nil && (hover || drag != nil) ? 3 : 0
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.2))
                Rectangle().fill(.white).frame(width: g.size.width * v)
            }
            .frame(height: height + grow).clipShape(Capsule())
            .overlay(alignment: .leading) {
                if let icon {
                    Image(systemName: icon, variableValue: icon.contains("wave") ? v : 1).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(g.size.width * v > 24 ? Color.black.opacity(0.65) : .white).frame(width: 34)
                        .transaction { $0.animation = nil }
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .animation(drag == nil ? .smooth(duration: 0.25) : nil, value: v)
            .animation(Motion.quick, value: grow)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { let n = min(1, max(0, $0.location.x / g.size.width)); if n == 0 || n == 1, let d = drag, d != n { Haptic.step() }; drag = n; onChange(n) }
                .onEnded { let n = min(1, max(0, $0.location.x / g.size.width)); onEnd?(n); drag = nil })
        }
        .frame(height: max(24, height))
        .onHover { on in
            hover = on
            guard onEnd == nil, enabled else { return }
            if on { target.value = value; target.change = onChange; ScrollTarget.current = target } else if ScrollTarget.current === target { ScrollTarget.current = nil }
        }
        .onChange(of: value) { target.value = value }
        .onDisappear { if ScrollTarget.current === target { ScrollTarget.current = nil } }
        .opacity(enabled ? 1 : 0.4)
        .allowsHitTesting(enabled)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(spoken ?? L("yüzde \(Int(value * 100))"))
        .accessibilityAdjustableAction { d in
            let n = min(1, max(0, value + (d == .increment ? 0.05 : -0.05)))
            onChange(n); onEnd?(n)
        }
    }
}

/// No scroll bars; a fade shows there is more below.
struct FadingScroll: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollIndicators(.never)
            .mask(VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .black.opacity(0.1)], startPoint: .top, endPoint: .bottom).frame(height: 16) })
    }
}

/// Placeholder drawn by us: the system one is too dim on black.
struct Hint: ViewModifier {
    let text: String, shown: Bool
    func body(content: Content) -> some View {
        content.overlay(alignment: .leading) { if shown { Text(text).foregroundStyle(Theme.secondary).allowsHitTesting(false).accessibilityHidden(true) } }
    }
}

/// One capsule selector for the whole app.
struct Choice<T: Hashable>: View {
    let options: [(String, T)]
    @Binding var value: T
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.1) { o in
                Button { value = o.1 } label: {
                    Text(o.0).font(.callout.weight(.medium)).padding(.horizontal, 10).frame(height: 24)
                        .foregroundStyle(value == o.1 ? .white : Theme.secondary)
                        .background(Capsule().fill(value == o.1 ? Color.white.opacity(0.2) : .clear)).contentShape(Capsule())
                }
                .buttonStyle(.press).accessibilityAddTraits(value == o.1 ? .isSelected : [])
            }
        }
        .animation(Motion.quick, value: value)
    }
}

struct Field: View {
    let label: String
    @Binding var text: String
    var icon: String?
    var body: some View {
        HStack(spacing: 6) {
            if let icon { Glyph(icon, size: 12).foregroundStyle(Brand(rawValue: icon)?.tint ?? Theme.secondary) }
            TextField("", text: $text).textFieldStyle(.plain).modifier(Hint(text: label, shown: text.isEmpty)).accessibilityLabel(label)
        }
        .font(.body).padding(.horizontal, 10).frame(height: 28).background(Capsule().fill(Theme.card))
    }
}
