import SwiftUI
import Combine

@MainActor final class PlayerModel: ObservableObject {
    /// One model for the window and the watch link.
    static let shared = PlayerModel()
    @Published var state = MusicState()
    @Published var art: UIImage?
    @Published var tint: Color = Color(white: 0.06)
    @Published var error: String?
    @Published var provider: MusicProvider?

    let artwork = ArtworkCenter()
    private var artBag: AnyCancellable?
    private var labelBag: AnyCancellable?
    private var artID: String?   // the track `art` belongs to
    /// Album asked for by a widget tap; the player opens it once connected.
    @Published var pendingAlbum: String?
    /// What the disc label shows: a chosen vinyl/custom artwork if any, otherwise the streaming cover.
    var discLabel: UIImage? { artwork.label ?? art }

    init() {
        LegacyCleanup.run()
        artBag = artwork.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        // The publisher fires before the value is stored, hence the hop.
        labelBag = artwork.labelChanges.sink { [weak self] _ in
            Task { @MainActor in
                guard !CommandLine.arguments.contains("-demo"), self?.state.track != nil else { return }
                self?.share()
            }
        }
    }

    /// The disc label of the current track only (`art` may still be the previous one while loading).
    var trackCover: UIImage? { artwork.label ?? (artID == state.track?.id ? art : nil) }

    /// Sends the track and what its disc label shows to the widget.
    private func share() {
        guard state.provider != .demo else { return }   // the demo never reaches the widget
        WidgetSync.save(state, tint: tint, cover: trackCover)
    }

    func open(_ u: URL) {
        guard let id = LunaraLink.albumID(from: u) else { return }
        pendingAlbum = id   // kept until the player is on screen, even if that takes a first connection
        if provider == nil { Task { await restore() } }
    }

    // MARK: Sleep timer
    /// Wall-clock deadline. The app is suspended when the screen locks, so a timer cannot fire then: while one is armed the
    /// screen is kept on, and the deadline is re-checked whenever the app becomes active again.
    @Published var sleepDeadline: Date?
    private var sleepTask: Task<Void, Never>?

    func setSleep(minutes: Int?) {
        sleepTask?.cancel()
        guard let minutes else { sleepDeadline = nil; updateAwake(); return }
        sleepDeadline = Date().addingTimeInterval(Double(minutes) * 60)
        updateAwake()
        sleepTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await self?.checkSleep()
            }
        }
    }
    func checkSleep() async {
        guard let d = sleepDeadline, Date() >= d else { return }
        sleepTask?.cancel(); sleepDeadline = nil
        updateAwake()
        await provider?.pause()
    }

    /// Called on every change that can matter: play or pause, the setting, the sleep timer, a disconnect.
    func updateAwake() {
        KeepAwake.update(playing: state.isPlaying, sleepArmed: sleepDeadline != nil)
    }

    // MARK: Save / notices
    @Published var notice: String?
    @Published var saved: Set<String> = []   // track IDs whose save was confirmed this session
    private var noticeTask: Task<Void, Never>?
    func flash(_ s: String) {
        noticeTask?.cancel(); withAnimation { notice = s }
        noticeTask = Task { try? await Task.sleep(nanoseconds: 3_000_000_000); if !Task.isCancelled { withAnimation { notice = nil } } }
    }
    func saveCurrent() async {
        guard let t = state.track else { return }
        if let err = await TrackActions.addToAppleLibrary(t.id) { flash(err) } else { saved.insert(t.id); flash(String(localized: "Added to your library")) }
    }

    private var artTask: Task<Void, Never>?
    private var busy = false   // a connect or restore is running
    private var restoreTask: Task<Void, Never>?

    private func apply(_ s: MusicState) {
        let changed = s.track?.id != state.track?.id
        let playChanged = s.isPlaying != state.isPlaying
        ListeningHistory.shared.observe(s, from: appleMusic)
        state = s
        // A new song while playing changes nothing here: the needle only drops and lifts on play and pause.
        VinylSound.shared.update(playing: s.isPlaying && s.track != nil)
        if playChanged { updateAwake() }
        guard changed else {
            if playChanged { share() }
            return
        }
        // The demo's songs are invented: an empty album clears the label without looking anything up online.
        if s.track == nil || s.provider == .demo { artwork.albumChanged(artist: "", album: "") }
        else if let t = s.track, !CommandLine.arguments.contains("-demo") { artwork.albumChanged(artist: t.artist, album: t.album) }
        artTask?.cancel()
        share()
        guard let u = s.track?.artworkURL else {
            // No artwork for this item (e.g. a local file): don't keep the previous cover.
            if s.track != nil || art != nil { withAnimation(.easeInOut(duration: 0.6)) { art = nil; tint = Color(white: 0.06) } }
            return
        }
        let id = s.track?.id
        artTask = Task {
            let data: Data?
            if u.isFileURL { data = try? Data(contentsOf: u) }   // the demo's drawn covers
            else { data = try? await URLSession.shared.data(from: u).0 }
            guard let d = data, let i = UIImage(data: d), !Task.isCancelled, state.track?.id == id else { return }
            artID = id
            withAnimation(.easeInOut(duration: 0.6)) { art = i; tint = (UserDefaults.standard.object(forKey: Pref.tint) as? Bool ?? true) ? Self.discTint(i) : Color(white: 0.06) }
            share()
        }
    }

    /// Launch with `-demo` to render the player with sample data (visual QA only).
    func loadDemo() {
        state = MusicState(track: Track(id: "demo", title: "Family Matters", artist: "Demo Artist", album: "Demo",
                                        artworkURL: nil, duration: 240), isPlaying: true, progress: 83)
        // CI only: `-artquery "Artist|Album"` runs a real artwork lookup on the demo record.
        if let i = CommandLine.arguments.firstIndex(of: "-artquery"), i + 1 < CommandLine.arguments.count {
            let p = CommandLine.arguments[i + 1].split(separator: "|", maxSplits: 1).map(String.init)
            if p.count == 2 { artwork.albumChanged(artist: p[0], album: p[1]) }
        }
        art = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 600)).image { c in
            let cg = c.cgContext
            let g = CGGradient(colorsSpace: nil, colors: [UIColor.systemOrange.cgColor, UIColor.brown.cgColor] as CFArray, locations: [0, 1])!
            cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: 600, y: 600), options: [])
        }
        if let a = art { tint = Self.discTint(a) }
    }

    /// Average colour of the artwork, darkened so the record stays a record.
    static func discTint(_ i: UIImage) -> Color {
        var px = [UInt8](repeating: 0, count: 4)
        guard let cg = i.cgImage, let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Color(white: 0.06) }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Color(red: Double(px[0]) / 255 * 0.22, green: Double(px[1]) / 255 * 0.22, blue: Double(px[2]) / 255 * 0.22)
    }

    private func wire(_ p: MusicProvider) {
        p.onState = { [weak self] s in Task { @MainActor in
            guard let self else { return }
            if self.provider === p || (self.provider == nil && self.busy) { self.apply(s) }
        } }
    }

    /// Asks for Apple Music access and makes it the source.
    func connect(_ p: MusicProvider) async {
        guard !busy else { return }   // ignore double taps and taps while a restore runs
        busy = true; defer { busy = false }
        wire(p)
        do {
            try await p.authorize()
            if let old = provider, old.kind == .demo, p.kind != .demo {   // from the demo to the real thing
                old.onState = nil; old.disconnect()
                clearScreen()
            }
            provider = p; error = nil
            if p.kind == .appleMusic { UserDefaults.standard.set(p.kind.rawValue, forKey: Pref.lastProvider) }
            if let am = p as? AppleMusicProvider { Task { await SuggestionsWriter.refresh(am) } }
        } catch {
            if isDemo { flash(error.localizedDescription) }   // the demo goes on, with a notice
            else { self.error = error.localizedDescription }
        }
    }

    /// Called when the tint setting flips so it applies to the current record immediately.
    func retint() {
        let on = UserDefaults.standard.object(forKey: Pref.tint) as? Bool ?? true
        withAnimation(.easeInOut(duration: 0.4)) { tint = (on && art != nil) ? Self.discTint(art!) : Color(white: 0.06) }
    }

    var appleMusic: AppleMusicProvider? { provider as? AppleMusicProvider }
    /// "Try it without Apple Music" is on screen (not the `-demo` screenshot mode, which has no provider).
    var isDemo: Bool { provider?.kind == .demo }

    private func clearScreen() {
        artTask?.cancel(); artID = nil; art = nil; tint = Color(white: 0.06); state = MusicState()
        VinylSound.shared.stop()
        updateAwake()
    }

    func disconnect() {
        guard let p = provider else { return }
        p.onState = nil; p.disconnect()
        provider = nil
        clearScreen()
        guard p.kind != .demo else { return }   // leaving the demo forgets nothing: it stored nothing
        UserDefaults.standard.removeObject(forKey: Pref.lastProvider)
        SuggestionsWriter.forget()
    }

    /// Silent reconnect on launch. Stays on the welcome screen, without an error, if it cannot.
    /// A second caller waits for the first. In the background it never prompts for access.
    func restore(background: Bool = false) async {
        if let running = restoreTask { await running.value; return }
        guard !busy, provider == nil,
              UserDefaults.standard.string(forKey: Pref.lastProvider) == ProviderKind.appleMusic.rawValue else { return }
        if background && !AppleMusicProvider.isAuthorized { return }
        let task = Task {
            await connect(AppleMusicProvider())
            error = nil
        }
        restoreTask = task
        await task.value
        restoreTask = nil
    }
}

struct PlayerView: View {
    @ObservedObject var m: PlayerModel
    @State private var showControls = !CommandLine.arguments.contains("-hidden")
    @State private var hideTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var panelHeight: CGFloat = 230      // of the landscape controls, measured
    @State private var openingAlbum = false            // a widget was tapped: its album page is on its way
    @State private var showQueue = CommandLine.arguments.contains("-queue")
    @State private var showAM = CommandLine.arguments.contains("-ambrowser")
    @State private var showSettings = CommandLine.arguments.contains("-settings") || CommandLine.arguments.contains("-history")
    @State private var showShare = CommandLine.arguments.contains("-sharecard")
    @State private var showArtwork = CommandLine.arguments.contains("-artwork")
    @State private var showAddToPlaylist = false
    @State private var showLyrics = CommandLine.arguments.contains("-lyrics")
#if APPSTORE
    @Environment(\.openURL) private var openURL
#endif
    @State private var catalog: CatalogTarget? = {
        let a = CommandLine.arguments
        if a.contains("-artistpage") { return CatalogTarget(kind: .artist, artist: "Demo Artist") }
        if a.contains("-albumpage") { return CatalogTarget(kind: .album, artist: "Demo Artist", album: "Demo") }
        return nil
    }()
    @AppStorage(Pref.labelSize) private var labelSizePref = LabelSize.medium.rawValue
    @AppStorage(Pref.autoHide) private var autoHide = true
    @AppStorage(Pref.vinylColor) private var vinylColor = VinylColor.auto.rawValue
    @AppStorage(Pref.theme) private var theme = AppTheme.auto.rawValue
    private var discColor: Color { VinylColor(rawValue: vinylColor)?.color ?? m.tint }

    private struct PanelHeight: PreferenceKey {
        static let defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }

    var body: some View {
        GeometryReader { g in
            let lm = LayoutMetrics(size: g.size)
            let wide = lm.shape != .portrait
            let side = lm.recordSide
            if wide {
                // Landscape: the sleeve and the record as large as fits; a tap brings the controls back for a few seconds, and
                // the picture then moves up and shrinks, so that nothing is written over it.
                let free = max(140, g.size.height - (showControls ? panelHeight : 0) - 16)
                let k = min(1, free / (side * 1.1))      // the tonearm's pivot stands a tenth above the sleeve
                composition(side)
                    .scaleEffect(k)
                    .offset(y: side * k * 0.05)
                    .frame(width: g.size.width, height: showControls ? free + 16 : g.size.height)
                    .frame(width: g.size.width, height: g.size.height, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture { if showControls && autoHide { hideTask?.cancel(); withAnimation(.easeInOut(duration: 0.35)) { showControls = false } } else { reveal() } }
                    .overlay(alignment: .bottom) {
                        VStack(spacing: 8) { info(lm.showsProgress); controls }
                            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 8)
                            .background(GeometryReader { p in Color.clear.preference(key: PanelHeight.self, value: p.size.height) })
                            .opacity(showControls ? 1 : 0).allowsHitTesting(showControls)
                    }
                    .onPreferenceChange(PanelHeight.self) { panelHeight = $0 }
            } else {
                portrait(g.size)
            }
        }
        .overlay(alignment: .top) { pill }
        .overlay(alignment: .top) { demoBadge }
        .overlay(alignment: .top) {
            if let n = m.notice {
                Text(n).font(.footnote.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, m.isDemo ? 44 : 8).padding(.horizontal, 20).transition(.opacity).allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { reveal() }
        .onAppear { if !CommandLine.arguments.contains("-demo") { reveal() } }
        .onChange(of: m.pendingAlbum, initial: true) { _, _ in openPending() }
        .onChange(of: m.isDemo) { _, demo in if !demo { openPending() } }
        .onChange(of: scenePhase) { _, p in if p == .active { Task { await m.checkSleep() } } }
        .onReceive(NotificationCenter.default.publisher(for: .discogsChanged)) { _ in m.artwork.reloadProviders() }
        .onChange(of: autoHide) { _, on in if on { reveal() } else { hideTask?.cancel(); showControls = true } }
        .sheet(isPresented: $showSettings) { SettingsView(m: m) }
        .sheet(isPresented: $showQueue) { QueueView(m: m) }
        .sheet(isPresented: $showAM) { AppleMusicLibraryView(m: m) }
#if !APPSTORE
        .fullScreenCover(isPresented: $showLyrics) { LyricsView(m: m) }
#endif
        .sheet(isPresented: $showAddToPlaylist) { AddToPlaylistView(m: m, trackID: m.state.track?.id ?? "") }
        .sheet(item: $catalog) { CatalogView(m: m, target: $0) }
        .sheet(isPresented: $showShare) { ShareCardSheet(m: m) }
        .sheet(isPresented: $showArtwork) { ArtworkSelectorView(art: m.artwork, streamingCover: m.art) }
        .background {
            ZStack {
                Color.black
                if let cs = (AppTheme(rawValue: theme) ?? .auto).colors {
                    LinearGradient(colors: cs, startPoint: .top, endPoint: .bottom)
                } else if let a = m.art {
                    Image(uiImage: a).resizable().scaledToFill().blur(radius: 80).opacity(0.35)
                }
            }.ignoresSafeArea()
        }
    }


    /// Full-screen record: disc fills the width with the real cover as its label, tonearm at the right edge,
    /// title bottom-left, controls underneath.
    var rim: AngularGradient {
        AngularGradient(stops: [
            .init(color: tintLight.opacity(0.12), location: 0.0), .init(color: tintLight.opacity(0.25), location: 0.2),
            .init(color: tintLight.opacity(0.7), location: 0.3), .init(color: tintLight, location: 0.4),
            .init(color: tintLight.opacity(0.9), location: 0.5), .init(color: tintLight.opacity(0.3), location: 0.58),
            .init(color: tintLight.opacity(0.7), location: 0.65), .init(color: tintLight, location: 0.72),
            .init(color: tintLight.opacity(0.35), location: 0.8), .init(color: tintLight.opacity(0.12), location: 0.92),
            .init(color: tintLight.opacity(0.12), location: 1.0)], center: .center)
    }

    func portrait(_ size: CGSize) -> some View {
        // Tall screens (iPad portrait) leave a big gap above the title: grow the record into it, but never into the ~330 pt controls block.
        let y0 = size.height * 0.06
        let d = max(120, min(size.width * 0.86, size.height * 0.56, size.height - y0 - 340))
        let x0 = (size.width - d) / 2 - size.width * 0.03
        let armLen = d * 0.535
        let aw = armLen * 0.16
        return ZStack(alignment: .topLeading) {
            Circle().fill(tintLight.opacity(0.22))   // soft purple haze behind the record
                .frame(width: d * 1.08, height: d * 1.08).blur(radius: 34)
                .offset(x: x0 - d * 0.04, y: y0 - d * 0.04)
            SpinningDisc(playing: m.state.isPlaying, color: discColor, label: m.discLabel, title: m.state.track?.title ?? "", labelScale: 0.46, inlineTitle: false)
                .frame(width: d, height: d)
                .contentShape(Circle()).discGestures(swipe: swipe, tap: discTapped)
                .offset(x: x0, y: y0)
            labelTarget(d).offset(x: x0 + d * (1 - labelFrac) / 2, y: y0 + d * (1 - labelFrac) / 2)
            Circle().strokeBorder(rim, lineWidth: 5)   // uneven glowing rim: bright arcs bottom-left and top-left
                .frame(width: d, height: d)
                .blur(radius: 1)
                .shadow(color: tintLight.opacity(0.9), radius: 12).shadow(color: tintLight.opacity(0.6), radius: 30)
                .allowsHitTesting(false)
                .offset(x: x0, y: y0)
            Tonearm(playing: m.state.isPlaying, length: armLen, playAngle: 12, glow: tintLight, onSet: setPlaying)
                .offset(x: x0 + d * 0.985 - aw * 1.1, y: y0 + d * 0.03 - aw * 1.1)
            VStack(alignment: .leading, spacing: 4) {
                Spacer()
                Button { openAlbum() } label: { Text(m.state.track?.title ?? String(localized: "Nothing playing")).font(.title2.bold()).lineLimit(2).multilineTextAlignment(.leading) }
                    .buttonStyle(.plain).foregroundStyle(.white).accessibilityHint("Opens the album")
                Button { openArtist() } label: { Text(m.state.track?.artist ?? "").font(.subheadline).foregroundStyle(tintLight).lineLimit(1) }
                    .buttonStyle(.plain).accessibilityHint("Opens the artist's discography")
                if let t = m.state.track, t.duration > 0 {
                    GlowProgress(value: min(m.state.progress, t.duration), total: t.duration, tint: tintLight, onSeek: seek).padding(.top, 6)
                    HStack { Text(fmt(m.state.progress)); Spacer(); Text("-" + fmt(max(0, t.duration - m.state.progress))) }
                        .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.6))
                }
                HStack(spacing: 0) {
                    Button {
                        Haptics.tap(.light); reveal()
                        Task { await m.provider?.setShuffle(!m.state.shuffle) }
                    } label: { modeIcon("shuffle", on: m.state.shuffle) }.accessibilityLabel("Shuffle")
                    Spacer(minLength: 4)
                    btn("backward.fill", String(localized: "Previous")) { await m.provider?.previous() }
                    Color.clear.frame(minWidth: 4, maxWidth: 22, maxHeight: 1)
                    Button {
                        Haptics.tap(.light); reveal()
                        Task { if m.state.isPlaying { await m.provider?.pause() } else { await m.provider?.play() } }
                    } label: {
                        Image(systemName: m.state.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 30)).foregroundStyle(tintLight)
                            .frame(width: 78, height: 78)
                            .background(Circle().fill(Color.black.opacity(0.35)))
                            .overlay(Circle().stroke(tintLight.opacity(0.9), lineWidth: 2))
                            .shadow(color: tintLight.opacity(0.6), radius: 14)
                    }.accessibilityLabel(m.state.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
                    Color.clear.frame(minWidth: 4, maxWidth: 22, maxHeight: 1)
                    btn("forward.fill", String(localized: "Next")) { await m.provider?.next() }
                    Spacer(minLength: 4)
                    Button {
                        Haptics.tap(.light); reveal()
                        Task { await m.provider?.setRepeat(m.state.repeatMode.next) }
                    } label: { modeIcon(m.state.repeatMode == .one ? "repeat.1" : "repeat", on: m.state.repeatMode != .off) }
                        .accessibilityLabel("Repeat")
                }
                .opacity(showControls ? 1 : 0).allowsHitTesting(showControls).padding(.top, 8)
                utilityRow.padding(.top, 2).padding(.horizontal, -10)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 24).padding(.bottom, 20)
            .frame(width: size.width, height: size.height, alignment: .bottomLeading)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    var labelFrac: CGFloat { (LabelSize(rawValue: labelSizePref) ?? .medium).scaled(0.46) }

    /// Invisible target over the centre label: tap or swipe cycles the artwork, long-press opens the selector.
    /// Does not touch the spinning disc underneath, so rotation and playback are unaffected.
    func labelTarget(_ d: CGFloat) -> some View {
        Circle().fill(Color.white.opacity(0.001))
            .frame(width: d * labelFrac, height: d * labelFrac)
            .onTapGesture {
                if m.isDemo { return }
                if m.state.track == nil { discTapped() }
                else if m.artwork.variants.count > 1 { Haptics.select(); m.artwork.cycle(1) }
                else { showArtwork = true }
            }
            .onLongPressGesture(minimumDuration: 0.45) { if !m.isDemo { Haptics.tap(.medium); showArtwork = true } }
            .gesture(DragGesture(minimumDistance: 24).onEnded { g in
                guard abs(g.translation.width) > abs(g.translation.height), abs(g.translation.width) > 30 else { return }
                // Nothing to cycle: behave like the record, so previous/next track still works across the label.
                if m.artwork.variants.count <= 1 { swipe(g.translation.width); return }
                Haptics.select(); m.artwork.cycle(g.translation.width < 0 ? 1 : -1)
            })
            .accessibilityLabel("Record label artwork").accessibilityHint("Double tap to change, long press for all editions")
    }

    /// Swipe on the record: left = previous track, right = next track (as the user asked).
    func swipe(_ dx: CGFloat) {
        Haptics.tap(.light); reveal()
        if CommandLine.arguments.contains("-demo") { return }
        Task { if dx < 0 { await m.provider?.previous() } else { await m.provider?.next() } }
    }
    /// Tap on the record while nothing is playing opens the music picker.
    func discTapped() {
        guard m.state.track == nil else { return }
        if m.appleMusic != nil { showAM = true }
        else { showSettings = true }
    }

    func seek(_ t: Double) {
        reveal()
        if CommandLine.arguments.contains("-demo") { return }
        Task { await m.provider?.seek(to: t) }
    }

    /// Tonearm drag result: arm on the record plays, arm lifted pauses.
    func setPlaying(_ on: Bool) {
        if CommandLine.arguments.contains("-demo") { return }
        Task { if on { await m.provider?.play() } else { await m.provider?.pause() } }
    }

    func composition(_ side: CGFloat) -> some View {
        let discX = m.state.isPlaying ? side * 0.82 : side * 0.45
        let armLen = side * 0.72, aw = armLen * 0.16
        return ZStack(alignment: .topLeading) {
            Circle().fill(tintLight.opacity(0.22))   // soft haze behind the record
                .frame(width: side * 1.08, height: side * 1.08).blur(radius: 34)
                .offset(x: discX - side * 0.04, y: -side * 0.04)
            SpinningDisc(playing: m.state.isPlaying, color: discColor, label: m.discLabel, title: m.state.track?.title ?? "", labelScale: 0.46, inlineTitle: false)
                .frame(width: side, height: side)
                .contentShape(Circle()).discGestures(swipe: swipe, tap: discTapped)
                .offset(x: discX)
            labelTarget(side).offset(x: discX + side * (1 - labelFrac) / 2, y: side * (1 - labelFrac) / 2)
            Circle().strokeBorder(rim, lineWidth: 5)   // uneven glowing rim
                .frame(width: side, height: side).blur(radius: 1)
                .shadow(color: tintLight.opacity(0.9), radius: 12).shadow(color: tintLight.opacity(0.6), radius: 30)
                .allowsHitTesting(false)
                .offset(x: discX)
            Group {
                if let a = m.art { Image(uiImage: a).resizable().scaledToFill() } else { Color(white: 0.15) }
            }
            .frame(width: side, height: side).clipped()
            .shadow(color: .black.opacity(0.7), radius: 24, y: 14)
            Tonearm(playing: m.state.isPlaying, length: armLen, playAngle: 12, glow: tintLight, onSet: setPlaying)
                .offset(x: side * 1.82 - aw * 1.1, y: side * 0.03 - aw * 1.1)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.9, dampingFraction: 0.85), value: m.state.isPlaying)
        .frame(width: side * 1.95, height: side, alignment: .topLeading)
        .accessibilityHidden(true)
    }
    func info(_ progress: Bool) -> some View {
        VStack(spacing: 4) {
        VStack(spacing: 2) {
                        Button { openAlbum() } label: { Text(m.state.track?.title ?? String(localized: "Nothing playing")).font(.title3.bold()) }
                            .buttonStyle(.plain).accessibilityHint("Opens the album")
                        Button { openArtist() } label: { Text(m.state.track?.artist ?? "").font(.subheadline).foregroundStyle(.white.opacity(0.65)) }
                            .buttonStyle(.plain).accessibilityHint("Opens the artist's discography")
                    }
                    .foregroundStyle(.white)

                    if progress, let t = m.state.track, t.duration > 0 {
                        GlowProgress(value: min(m.state.progress, t.duration), total: t.duration, tint: .white, onSeek: seek)
                            .padding(.horizontal, 40)
                        HStack { Text(fmt(m.state.progress)); Spacer(); Text(fmt(t.duration)) }
                            .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.65)).padding(.horizontal, 40)
                    }
        }
    }
    /// Says why nothing is heard, and is the way out of the demo.
    @ViewBuilder private var demoBadge: some View {
        if m.isDemo {
            Menu {
                Button { Task { await m.connect(AppleMusicProvider()) } } label: { Label("Connect Apple Music", systemImage: "music.note") }
                Button { m.disconnect() } label: { Label("Leave the demo", systemImage: "xmark.circle") }
            } label: {
                Text("Demo: no sound")
                    .font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.vertical, 6).contentShape(Rectangle())
            }
        }
    }

    @ViewBuilder var pill: some View {
        if m.state.track == nil, !m.isDemo, !openingAlbum, catalog == nil, m.provider != nil || m.state.provider != nil {
            Text(pillText)
                .font(.footnote.weight(.medium)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule()).padding(.top, 8)
        }
    }

    var pillText: String {
        // state.provider is only set once the provider has actually answered.
        return m.state.provider == nil ? String(localized: "Connecting to Apple Music") : String(localized: "Apple Music connected. Pick something from the library button")
    }

    /// Controls fade out like the reference video; a tap brings them back for a few seconds.
    func reveal() {
        withAnimation(.easeInOut(duration: 0.3)) { showControls = true }
        hideTask?.cancel()
        guard autoHide else { return }
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { withAnimation(.easeIn(duration: 0.5)) { showControls = false } }
        }
    }

    /// A widget tap: close whatever is on screen, then show the album page.
    func openPending() {
        guard let id = m.pendingAlbum, m.provider != nil, !m.isDemo else { return }
        m.pendingAlbum = nil
        openingAlbum = true
        let covered = showSettings || showQueue || showAM || showLyrics || showArtwork || showAddToPlaylist || showShare || catalog != nil
        showSettings = false; showQueue = false; showAM = false; showLyrics = false
        showArtwork = false; showAddToPlaylist = false; showShare = false; catalog = nil
        Task {
            // On a cold launch the player has only just appeared: a sheet asked for too early is dropped.
            try? await Task.sleep(nanoseconds: covered ? 600_000_000 : 300_000_000)
            catalog = CatalogTarget(kind: .album, artist: "", albumID: id)
            openingAlbum = false
        }
    }

#if APPSTORE
    func openInAppleMusic() {
        reveal()
        guard !CommandLine.arguments.contains("-demo"), let t = m.state.track, let am = m.appleMusic else { return }
        Task { if let u = await am.appleMusicURL(for: t) { openURL(u) } }
    }
#endif

    func openArtist() {
        guard !m.isDemo, let t = m.state.track, !t.artist.isEmpty else { return }
        reveal()
        catalog = CatalogTarget(kind: .artist, artist: t.artist)
    }
    func openAlbum() {
        guard !m.isDemo, let t = m.state.track, !t.album.isEmpty else { return }
        reveal()
        catalog = CatalogTarget(kind: .album, artist: t.artist, album: t.album, songID: t.id)
    }

    /// Library / queue / settings icons: they share the width there is (the folded Duo is narrow), up to a comfortable spacing.
    var utilityRow: some View {
        HStack(spacing: 0) {
            if showsLibraryButton {
                Button { showAM = true } label: { utilIcon("square.stack") }.accessibilityLabel("Library")
            }
            Button { showSettings = true } label: { utilIcon("gearshape") }.accessibilityLabel("Settings")
            Button { showQueue = true } label: { utilIcon("list.bullet") }.accessibilityLabel("Queue")
            Menu {
                Button { Task { await m.saveCurrent() } } label: {
                    Label("Add to Apple Music library", systemImage: "heart")
                }
                Button { showAddToPlaylist = true } label: { Label("Add to playlist…", systemImage: "text.badge.plus") }
                Button { showShare = true } label: { Label("Share this record", systemImage: "square.and.arrow.up") }
            } label: { utilIcon(m.state.track.map { m.saved.contains($0.id) } == true ? "heart.fill" : "heart") }
                .accessibilityLabel("Save or add to playlist").disabled(m.state.track == nil || m.isDemo)
#if APPSTORE
            Button { openInAppleMusic() } label: { utilIcon("arrow.up.forward.app") }
                .accessibilityLabel("Open in Apple Music").disabled(m.state.track == nil || m.isDemo)
#else
            Button { showLyrics = true } label: { utilIcon("quote.bubble") }.accessibilityLabel("Lyrics").disabled(m.isDemo)
#endif
            Menu {
                if let d = m.sleepDeadline {
                    Text("Pauses at \(d.formatted(date: .omitted, time: .shortened))")
                    Button("Cancel timer", role: .destructive) { m.setSleep(minutes: nil) }
                }
                ForEach([5, 15, 30, 45, 60], id: \.self) { n in Button("\(n) minutes") { m.setSleep(minutes: n); reveal() } }
                Text("Keeps the screen on until it ends")
            } label: { utilIcon(m.sleepDeadline == nil ? "moon.zzz" : "moon.zzz.fill") }.accessibilityLabel("Sleep timer")
            AirPlayButton().frame(width: 40, height: 44).frame(maxWidth: .infinity).accessibilityLabel("AirPlay")
            Button { showArtwork = true } label: { utilIcon("opticaldisc") }.accessibilityLabel("Vinyl artwork").disabled(m.isDemo)
        }
        .frame(maxWidth: 560).frame(maxWidth: .infinity)
        .opacity(showControls ? 1 : 0).allowsHitTesting(showControls)
    }
    private var showsLibraryButton: Bool {
        m.appleMusic != nil || CommandLine.arguments.contains("-demo") || CommandLine.arguments.contains("-ambrowser")
    }
    func modeIcon(_ n: String, on: Bool) -> some View {
        Image(systemName: n).font(.system(size: 20, weight: .semibold))
            .foregroundStyle(on ? tintLight : .white.opacity(0.55))
            .shadow(color: on ? tintLight.opacity(0.7) : .clear, radius: 6)
            .frame(minWidth: 44, minHeight: 44)
    }
    func utilIcon(_ n: String) -> some View {
        Image(systemName: n).font(.system(size: 20)).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
    }
    /// Lightened record colour used for accents (progress, play ring); near-white when the record is black.
    var tintLight: Color {
        let c = UIColor(discColor)
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        return sat < 0.1 ? Color(white: 0.92) : Color(hue: Double(h), saturation: Double(min(sat, 0.45)), brightness: 0.95)
    }

    var controls: some View {
        VStack(spacing: 6) {
                    HStack(spacing: 30) {
                        Button {
                            Haptics.tap(.light); reveal()
                            Task { await m.provider?.setShuffle(!m.state.shuffle) }
                        } label: { modeIcon("shuffle", on: m.state.shuffle) }.accessibilityLabel("Shuffle")
                        btn("backward.fill", String(localized: "Previous")) { await m.provider?.previous() }
                        btn(m.state.isPlaying ? "pause.circle.fill" : "play.circle.fill",
                            m.state.isPlaying ? String(localized: "Pause") : String(localized: "Play"), big: true) {
                            if m.state.isPlaying { await m.provider?.pause() } else { await m.provider?.play() }
                        }
                        btn("forward.fill", String(localized: "Next")) { await m.provider?.next() }
                        Button {
                            Haptics.tap(.light); reveal()
                            Task { await m.provider?.setRepeat(m.state.repeatMode.next) }
                        } label: { modeIcon(m.state.repeatMode == .one ? "repeat.1" : "repeat", on: m.state.repeatMode != .off) }
                            .accessibilityLabel("Repeat")
                    }
                    utilityRow
        }
        .opacity(showControls ? 1 : 0)
        .allowsHitTesting(showControls)
    }

    func fmt(_ t: TimeInterval) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }

    func btn(_ icon: String, _ label: String, big: Bool = false, _ a: @escaping () async -> Void) -> some View {
        Button {
            Haptics.tap(.light)
            reveal()
            Task { await a() }
        } label: {
            Image(systemName: icon).font(.system(size: big ? 52 : 26)).foregroundStyle(.white)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(label)
    }
}

/// Slim progress bar with a knob and a soft glow. Tap or drag to seek; the seek is sent when the finger lifts.
struct GlowProgress: View {
    var value: Double
    var total: Double
    var tint: Color
    var onSeek: ((Double) -> Void)? = nil
    @State private var dragFrac: Double?
    var body: some View {
        GeometryReader { g in
            let live = total > 0 ? min(max(value / total, 0), 1) : 0
            let f = CGFloat(dragFrac ?? live)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15)).frame(height: 4)
                Capsule().fill(tint).frame(width: g.size.width * f, height: 4).shadow(color: tint.opacity(0.7), radius: 5)
                Circle().fill(tint).frame(width: dragFrac == nil ? 14 : 20, height: dragFrac == nil ? 14 : 20)
                    .offset(x: max(0, g.size.width * f - (dragFrac == nil ? 7 : 10)))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in dragFrac = Double(min(max(v.location.x / max(g.size.width, 1), 0), 1)) }
                .onEnded { v in
                    let fr = Double(min(max(v.location.x / max(g.size.width, 1), 0), 1))
                    dragFrac = nil
                    onSeek?(fr * total)
                })
        }.frame(height: 32)
    }
}


extension View {
    /// Horizontal swipe (>40 pt) and plain tap on the record.
    func discGestures(swipe: @escaping (CGFloat) -> Void, tap: @escaping () -> Void) -> some View {
        self.onTapGesture(perform: tap)
            .gesture(DragGesture(minimumDistance: 30).onEnded { g in
                if abs(g.translation.width) > 40, abs(g.translation.width) > abs(g.translation.height) { swipe(g.translation.width) }
            })
    }
}
