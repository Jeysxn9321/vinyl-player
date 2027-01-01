// Left out of App Store builds (compilation condition APPSTORE): the lyrics source has no licence.
#if !APPSTORE
import SwiftUI
import NaturalLanguage
#if canImport(Translation)
import Translation
#endif

/// Lyrics from LRCLIB (https://lrclib.net), a free community database. Apple Music does not give third-party
/// apps its lyrics, so a song missing from LRCLIB simply has none here. Time-synced when LRCLIB has timestamps.
struct LyricLine: Identifiable, Equatable {
    let id: Int
    var time: TimeInterval?
    var text: String
}

enum LyricsLoader {
    enum Result: Equatable { case lines([LyricLine], synced: Bool), instrumental, none }
    private static var cache: [String: Result] = [:]

    static func load(_ t: Track) async -> Result? {
        let key = "\(t.artist)|\(t.title)|\(t.album)"
        if let c = cache[key] { return c }
        guard let r = await fetch(t) else { return nil }   // network error: don't cache, allow retry
        cache[key] = r
        return r
    }

    private struct Hit: Decodable {
        var instrumental: Bool?; var plainLyrics: String?; var syncedLyrics: String?
        var trackName: String?; var duration: Double?
    }

    private static func request(_ path: String, _ q: [String: String]) async -> (Data, Int)? {
        var c = URLComponents(string: "https://lrclib.net/api/\(path)")!
        c.queryItems = q.map { .init(name: $0.key, value: $0.value) }
        var r = URLRequest(url: c.url!)
        r.setValue("Lunara/1.0 (https://github.com/Jeysxn9321/vinyl-player)", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 15
        guard let (d, resp) = try? await URLSession.shared.data(for: r), let h = resp as? HTTPURLResponse else { return nil }
        return (d, h.statusCode)
    }

    private static func fetch(_ t: Track) async -> Result? {
        let artist = t.artist.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces) ?? t.artist
        var q = ["artist_name": artist, "track_name": t.title]
        if !t.album.isEmpty { q["album_name"] = t.album }
        if t.duration > 0 { q["duration"] = String(Int(t.duration.rounded())) }
        guard let (d, status) = await request("get", q) else { return nil }
        var hit: Hit?
        if status == 200 { hit = try? JSONDecoder().decode(Hit.self, from: d) }
        else if status == 404 {
            // Exact match failed (album name / duration differ): fall back to a looser search.
            guard let (sd, ss) = await request("search", ["artist_name": artist, "track_name": t.title]), ss == 200 else { return ss404(status) }
            let hits = (try? JSONDecoder().decode([Hit].self, from: sd)) ?? []
            hit = hits.first { t.duration <= 0 || abs(($0.duration ?? 0) - t.duration) < 6 } ?? hits.first
        } else { return nil }
        guard let hit else { return Result.none }
        if hit.instrumental == true { return .instrumental }
        if let s = hit.syncedLyrics, !s.isEmpty {
            let lines = parseLRC(s)
            if !lines.isEmpty { return .lines(lines, synced: true) }
        }
        if let p = hit.plainLyrics, !p.isEmpty {
            let lines = p.components(separatedBy: "\n").enumerated().map { LyricLine(id: $0.offset, time: nil, text: $0.element) }
            return .lines(lines, synced: false)
        }
        return Result.none
    }
    private static func ss404(_ s: Int) -> Result? { s == 404 ? Result.none : nil }

    /// Handles CRLF, several timestamps on one line (`[00:10.0][00:50.0]text`) and ignores tags like `[ar:Artist]`.
    static func parseLRC(_ s: String) -> [LyricLine] {
        var stamped: [(TimeInterval, String)] = []
        for rawLine in s.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }) {
            var rest = Substring(rawLine.trimmingCharacters(in: .whitespaces))
            var times: [TimeInterval] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<close].split(separator: ":")
                guard parts.count == 2, let mm = Double(parts[0]), let ss = Double(parts[1]) else { break }
                times.append(mm * 60 + ss)
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            for t in times { stamped.append((t, text)) }
        }
        return stamped.sorted { $0.0 < $1.0 }.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }
}

struct LyricsView: View {
    @ObservedObject var m: PlayerModel
    @Environment(\.dismiss) private var dismiss
    @State private var result: LyricsLoader.Result?
    @State private var failed = false
    enum Mode { case original, romanised, translated }
    @State private var mode = Mode.original
    @State private var translations: [Int: String] = [:]
    @State private var romanised: [Int: String] = [:]
    @State private var transTrigger = 0
    @State private var transNote: String?
    @State private var transFor: String?
    @State private var transSource: Locale.Language?
    @State private var transFrom = 0          // the line playing when the translation starts: it goes first
    /// Once translation is picked it stays on: the next songs are translated as soon as their lyrics are there.
    @AppStorage("lyricsTranslate") private var alwaysTranslate = false
    private var demo: Bool { CommandLine.arguments.contains("-demo") }

    static let demoLines: [LyricLine] = [
        "Demo lyrics for screenshots only", "Not a real song", "Just some sample words", "To show the layout",
        "The current line is bright", "The others stay soft", "Tap a line to jump there",
    ].enumerated().map { LyricLine(id: $0.offset, time: Double($0.offset) * 12, text: $0.element) }

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width > g.size.height
            ZStack {
                // Apple Music look: a soft colour wash taken from the cover.
                LinearGradient(colors: [m.tint.opacity(1), m.tint.opacity(0.55), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(Color.black.opacity(0.25)).ignoresSafeArea()
                if wide {
                    HStack(spacing: 0) {
                        sideColumn(width: g.size.width * 0.42, height: g.size.height)
                        content.padding(.leading, 40).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    controls.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    VStack(spacing: 0) { header; content }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: m.state.track?.id) { await load() }
        .modifier(TranslateIfPossible(lines: currentLines, source: transSource, from: transFrom, trigger: transTrigger,
                                      some: { received($0, finished: $1) }, fail: { transNote = String(localized: "Couldn't translate this song.") }))
    }

    /// Landscape: big cover, title and artist on the left, lyrics on the right.
    private func sideColumn(width: CGFloat, height: CGFloat) -> some View {
        let side = max(120, min(height * 0.5, width - 120, 300))
        return VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 0)
            Group {
                if let a = m.art { Image(uiImage: a).resizable().scaledToFill() } else { Color.white.opacity(0.15) }
            }.frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
            VStack(alignment: .leading, spacing: 3) {
                Text(m.state.track?.title ?? String(localized: "Lyrics")).font(.title3.bold()).lineLimit(2)
                Text(m.state.track?.artist ?? "").font(.body).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }.frame(width: side, alignment: .leading)
            Spacer(minLength: 0)
        }
        .frame(width: width, alignment: .center)
        .padding(.vertical, 24)
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").font(.subheadline.bold()).padding(10).background(.white.opacity(0.18), in: Circle())
        }.foregroundStyle(.white)
    }

    /// Original / romanised / translated. Romanising uses the system's own transliteration (works offline, any iOS).
    /// Translating uses Apple's on-device Translation framework, which needs iOS 18; there is no cloud service and no key.
    private var controls: some View {
        HStack(spacing: 10) {
            if case .lines = result {
                Menu {
                    Button { mode = .original; transNote = nil; alwaysTranslate = false } label: { Label("Original", systemImage: mode == .original ? "checkmark" : "textformat") }
                    Button { romanise(); mode = .romanised; transNote = nil; alwaysTranslate = false } label: { Label("Romanised (Latin letters)", systemImage: mode == .romanised ? "checkmark" : "character") }
                    if translationAvailable {
                        Button { alwaysTranslate = true; startTranslation() } label: {
                            Label("Translate to your language", systemImage: mode == .translated ? "checkmark" : "globe")
                        }
                    } else {
                        Text("Translation needs iOS 18")
                    }
                } label: {
                    Image(systemName: "character.bubble").font(.subheadline.bold()).padding(10).background(.white.opacity(0.18), in: Circle())
                }.foregroundStyle(.white).accessibilityLabel("Lyrics language")
            }
            closeButton
        }
    }

    private var translationAvailable: Bool {
        #if canImport(Translation)
        if #available(iOS 18, *) { return true }
        #endif
        return false
    }

    private func shown(_ l: LyricLine) -> String {
        switch mode {
        case .original: return l.text
        case .romanised: return romanised[l.id] ?? l.text
        case .translated: return translations[l.id] ?? l.text
        }
    }

    /// Done once when picked, not at every refresh of the screen.
    private func romanise() {
        let lines = currentLines
        let japanese = Romaniser.isJapanese(lines.map(\.text))
        romanised = Dictionary(lines.map { ($0.id, Romaniser.romanise($0.text, japanese: japanese)) }, uniquingKeysWith: { a, _ in a })
    }

    private var header: some View {
        HStack(spacing: 12) {
            Group {
                if let a = m.art { Image(uiImage: a).resizable().scaledToFill() } else { Color.white.opacity(0.15) }
            }.frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(m.state.track?.title ?? String(localized: "Lyrics")).font(.headline).lineLimit(1)
                Text(m.state.track?.artist ?? "").font(.subheadline).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer()
            controls
        }
        .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 8)
    }

    @ViewBuilder var content: some View {
        if let result {
            switch result {
            case .instrumental: note(String(localized: "Instrumental"))
            case .none: note(String(localized: "No lyrics found for this song.\nLyrics come from LRCLIB."))
            case .lines(let lines, let synced): lyrics(lines, synced: synced)
            }
        } else if failed { note(String(localized: "Couldn't reach the lyrics service. Check your connection.")) }
        else { ProgressView() }
    }

    func note(_ s: String) -> some View {
        Text(s).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center).padding(32)
    }

    func lyrics(_ lines: [LyricLine], synced: Bool) -> some View {
        let now = m.state.progress
        let current = synced ? lines.lastIndex { ($0.time ?? .infinity) <= now + 0.25 } : nil
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    Spacer().frame(height: 40)
                    if let transNote { Text(transNote).font(.caption).foregroundStyle(.white.opacity(0.5)) }
                    ForEach(Array(lines.enumerated()), id: \.element.id) { i, l in
                        let d = current.map { abs(i - $0) } ?? 0
                        let on = !synced || i == current
                        Text(l.text.isEmpty ? "•••" : shown(l))
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(.white.opacity(on ? 1 : (current.map { i < $0 } == true ? 0.3 : 0.45)))
                            .blur(radius: on ? 0 : min(CGFloat(d) * 0.6, 3))
                            .scaleEffect(on ? 1 : 0.93, anchor: .leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { if let t = l.time { Task { await m.provider?.seek(to: t) } } }
                            .id(l.id)
                    }
                    if mode == .romanised { Text("Romanised by the system; may be approximate").font(.caption).foregroundStyle(.white.opacity(0.5)) }
                    if !synced { Text("Not time-synced").font(.caption).foregroundStyle(.white.opacity(0.5)) }
                    Text("Lyrics: LRCLIB community database").font(.caption2).foregroundStyle(.white.opacity(0.4)).padding(.top, 12)
                    Spacer().frame(height: 220)
                }
                .padding(.horizontal, 24)
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: current)
            }
            .onChange(of: current) { _, c in if let c { withAnimation(.spring(response: 0.6, dampingFraction: 0.9)) { proxy.scrollTo(c, anchor: UnitPoint(x: 0.5, y: 0.3)) } } }
        }
    }

    private var currentLines: [LyricLine] { if case .lines(let l, _) = result { return l }; return [] }

    func load() async {
        result = nil; failed = false; mode = .original; translations = [:]; romanised = [:]; transNote = nil
        if demo { result = .lines(Self.demoLines, synced: true); return }
        guard let t = m.state.track else { result = LyricsLoader.Result.none; return }
        let r = await LyricsLoader.load(t)
        guard !Task.isCancelled, m.state.track?.id == t.id else { return }
        if let r { result = r } else { failed = true }
        if alwaysTranslate, translationAvailable, !currentLines.isEmpty { startTranslation() }
    }

    // MARK: translation
    /// Finished translations of this session, by song and language: shown at once the next time.
    private static var translated: [String: [Int: String]] = [:]
    private var translationKey: String { (m.state.track?.id ?? "") + "|" + Locale.current.language.minimalIdentifier }

    private func startTranslation() {
        let lines = currentLines
        guard !lines.isEmpty else { return }
        transNote = nil
        if let ready = Self.translated[translationKey] { translations = ready; mode = .translated; return }
        // The language is found here, on the phone, so the translator neither guesses nor asks.
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(lines.map(\.text).joined(separator: "\n"))
        let source = recognizer.dominantLanguage.map { Locale.Language(identifier: $0.rawValue) }
        if let source, source.languageCode == Locale.current.language.languageCode {
            mode = .original
            transNote = String(localized: "Already in your language.")
            return
        }
        let now = m.state.progress
        transFrom = lines.lastIndex { ($0.time ?? .infinity) <= now } ?? 0
        transSource = source
        transFor = translationKey
        translations = [:]
        mode = .translated
        transTrigger += 1
    }

    private func received(_ part: [Int: String], finished: Bool) {
        guard transFor == translationKey else { return }   // the song changed meanwhile
        translations = part
        if finished { Self.translated[translationKey] = part }
    }
}

/// Applies the iOS 18 translation task only where the framework exists.
struct TranslateIfPossible: ViewModifier {
    let lines: [LyricLine]; let source: Locale.Language?; let from: Int; let trigger: Int
    let some: ([Int: String], Bool) -> Void; let fail: () -> Void
    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 18, *) {
            content.modifier(TranslateHost(lines: lines, source: source, from: from, trigger: trigger, some: some, fail: fail))
        } else { content }
        #else
        content
        #endif
    }
}

/// The order in which lines are translated: from the one playing to the end, then the beginning. A repeated line
/// (a chorus) is asked for once.
enum TranslationOrder {
    static func groups(_ lines: [LyricLine], from: Int) -> [(text: String, ids: [Int])] {
        let start = min(max(from, 0), lines.count)
        let ordered = Array(lines[start...]) + Array(lines[..<start])
        var place: [String: Int] = [:]
        var out: [(text: String, ids: [Int])] = []
        for l in ordered where !l.text.isEmpty {
            if let p = place[l.text] { out[p].ids.append(l.id) }
            else { place[l.text] = out.count; out.append((l.text, [l.id])) }
        }
        return out
    }
}

#if canImport(Translation)
@available(iOS 18.0, *)
struct TranslateHost: ViewModifier {
    let lines: [LyricLine]; let source: Locale.Language?; let from: Int; let trigger: Int
    let some: ([Int: String], Bool) -> Void; let fail: () -> Void
    @State private var config: TranslationSession.Configuration?
    func body(content: Content) -> some View {
        content
            .translationTask(config) { session in
                let groups = TranslationOrder.groups(lines, from: from)
                let requests = groups.enumerated().map {
                    TranslationSession.Request(sourceText: $0.element.text, clientIdentifier: String($0.offset))
                }
                do {
                    var out: [Int: String] = [:]
                    var count = 0
                    // Lines are shown as they come, not at the end.
                    for try await answer in session.translate(batch: requests) {
                        guard let c = answer.clientIdentifier, let g = Int(c), groups.indices.contains(g) else { continue }
                        for id in groups[g].ids { out[id] = answer.targetText }
                        count += 1
                        if count <= 4 || count % 4 == 0 { some(out, false) }
                    }
                    some(out, count == groups.count)
                } catch {
                    if !Task.isCancelled && !(error is CancellationError) { fail() }
                }
            }
            .onChange(of: trigger) { _, _ in
                let next = Self.configuration(source)
                // the same languages again: only a changed version runs the task again
                if let old = config, old.source == next.source, old.target == next.target {
                    config?.invalidate()
                } else {
                    config = next
                }
            }
    }

    /// The fast on-device model where there is a choice (iOS 26.4 and later).
    private static func configuration(_ source: Locale.Language?) -> TranslationSession.Configuration {
        if #available(iOS 26.4, *) {
            return .init(source: source, target: Locale.current.language, preferredStrategy: .lowLatency)
        }
        return .init(source: source, target: Locale.current.language)
    }
}
#endif
#endif
