import SwiftUI

/// The picture of the record that is playing, 4:5. Laid out at phone size and rendered at 3x (1080 x 1350), so that the
/// record and the arm keep the line widths they have on screen. Static views only.
struct ShareCard: View {
    var title: String
    var artist: String
    var cover: UIImage?
    var label: UIImage?
    var tint: Color
    var discColor: Color
    var theme: AppTheme
    var pattern: VinylPattern
    var labelStyle: LabelStyle
    var labelSize: LabelSize
    var sheen: Bool
    var dust: Bool

    static let size = CGSize(width: 360, height: 450)
    static let scale: CGFloat = 3
    private let d: CGFloat = 280
    private let x0: CGFloat = 38
    private let y0: CGFloat = 30

    /// Lightened record colour, as the player uses for its rim.
    private var light: Color {
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(discColor).getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        return sat < 0.1 ? Color(white: 0.92) : Color(hue: Double(h), saturation: Double(min(sat, 0.45)), brightness: 0.95)
    }

    private var rim: AngularGradient {
        let points: [(Double, Double)] = [(0, 0.12), (0.2, 0.25), (0.3, 0.7), (0.4, 1), (0.5, 0.9), (0.58, 0.3),
                                          (0.65, 0.7), (0.72, 1), (0.8, 0.35), (0.92, 0.12), (1, 0.12)]
        let color = light
        let stops = points.map { Gradient.Stop(color: color.opacity($0.1), location: $0.0) }
        return AngularGradient(stops: stops, center: .center)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            record
            arm
            sleeve
            texts
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    private var background: some View {
        ZStack {
            Color.black
            LinearGradient(colors: theme.colors ?? [tint, .black], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [light.opacity(0.28), .clear], center: .center, startRadius: 20, endRadius: 260)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var record: some View {
        ZStack {
            VinylDisc(color: discColor, label: label, title: labelStyle == .text ? title : "",
                      labelScale: labelSize.scaled(0.46), pattern: pattern, dust: dust, labelStyle: labelStyle)
            if sheen {
                Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.34), .clear, .clear, .white.opacity(0.26), .clear],
                                              center: .center))
            }
            Circle().strokeBorder(rim, lineWidth: 5)
                .blur(radius: 1)
                .shadow(color: light.opacity(0.9), radius: 12)
        }
        .frame(width: d, height: d)
        .offset(x: x0, y: y0)
    }

    private var arm: some View {
        let length = d * 0.535
        let aw = length * 0.16
        return Tonearm(playing: true, length: length, playAngle: 12, glow: light)
            .offset(x: x0 + d * 0.985 - aw * 1.1, y: y0 + d * 0.03 - aw * 1.1)
    }

    @ViewBuilder private var sleeve: some View {
        if let cover {
            Image(uiImage: cover).resizable().scaledToFill()
                .frame(width: 112, height: 112).clipped()
                .shadow(color: .black.opacity(0.7), radius: 14, y: 8)
                .offset(x: 20, y: 232)
        }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 3) {
            Spacer()
            Text(title).font(.system(size: 22, weight: .bold)).lineLimit(2)
            Text(artist).font(.system(size: 15)).foregroundStyle(light).lineLimit(1)
            Text("Lunara").font(.system(size: 15, weight: .thin)).foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.bottom, 16)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .bottomLeading)
    }
}

/// Shows the picture and shares it. Lunara writes nothing to Photos itself.
struct ShareCardSheet: View {
    @ObservedObject var m: PlayerModel
    @Environment(\.dismiss) private var dismiss
    @State private var picture: UIImage?
    @State private var file: URL?
    @State private var link: URL?

    /// Redrawn when the song changes or its cover arrives.
    private var key: String { (m.state.track?.id ?? "") + (m.trackCover == nil ? "" : "+cover") }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                preview
                buttons
            }
            .padding()
            .navigationTitle("Share this record").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .task(id: key) { await make() }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var preview: some View {
        if let picture {
            Image(uiImage: picture).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel("Picture of the record")
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var buttons: some View {
        if let file, let picture {
            ShareLink(item: file, preview: SharePreview(m.state.track?.title ?? "Lunara", image: Image(uiImage: picture))) {
                Label("Share picture", systemImage: "square.and.arrow.up")
            }.buttonStyle(.borderedProminent)
        }
        if let link {
            ShareLink(item: link) { Label("Share the song link", systemImage: "link") }
        }
    }

    private func make() async {
        link = nil
        guard let t = m.state.track else { return }
        let image = render(t)
        picture = image
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("Lunara.png")
        if let data = image?.pngData(), (try? data.write(to: u, options: .atomic)) != nil { file = u } else { file = nil }
        guard !CommandLine.arguments.contains("-demo"), let am = m.appleMusic,
              let found = await am.appleMusicURL(for: t), !found.path.hasSuffix("/search") else { return }   // a search page is no song link
        link = found
    }

    private func render(_ t: Track) -> UIImage? {
        let d = UserDefaults.standard
        func flag(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) as? Bool ?? fallback }
        let color = VinylColor(rawValue: d.string(forKey: Pref.vinylColor) ?? "")?.color ?? m.tint
        let card = ShareCard(title: t.title, artist: t.artist,
                             cover: m.art, label: m.discLabel, tint: m.tint, discColor: color,
                             theme: AppTheme(rawValue: d.string(forKey: Pref.theme) ?? "") ?? .auto,
                             pattern: VinylPattern(rawValue: d.string(forKey: Pref.pattern) ?? "") ?? .plain,
                             labelStyle: LabelStyle(rawValue: d.string(forKey: Pref.labelStyle) ?? "") ?? .artwork,
                             labelSize: LabelSize(rawValue: d.string(forKey: Pref.labelSize) ?? "") ?? .medium,
                             sheen: flag(Pref.fxSheen, true), dust: flag(Pref.fxDust, false))
        let renderer = ImageRenderer(content: card)
        renderer.scale = ShareCard.scale
        renderer.isOpaque = true
        return renderer.uiImage
    }
}
