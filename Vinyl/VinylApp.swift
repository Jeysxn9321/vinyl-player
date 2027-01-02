import SwiftUI

@main struct VinylApp: App {
    @StateObject private var model = PlayerModel.shared
    /// Runs on every launch, including a background one for a watch request.
    init() {
        CrashReports.start()
        WatchLink.shared.activate()
    }
    /// `-frame 740x540` renders the player at a fixed size (layout QA for foldable-sized canvases).
    static var demoSize: CGSize? {
        guard let i = CommandLine.arguments.firstIndex(of: "-frame"), i + 1 < CommandLine.arguments.count else { return nil }
        let p = CommandLine.arguments[i + 1].split(separator: "x").compactMap { Double($0) }
        return p.count == 2 ? CGSize(width: p[0], height: p[1]) : nil
    }
    var body: some Scene {
        WindowGroup {
            root.onOpenURL { model.open($0) }
        }
    }
    @ViewBuilder private var root: some View {
        if CommandLine.arguments.contains("-widget") {
            // CI screenshot of the home-screen widget (small and medium), with and without data.
            let snap = WidgetSnapshot(title: "Family Matters", artist: "Demo Artist", isPlaying: true,
                                      tintR: 0.9, tintG: 0.55, tintB: 0.25)
            ZStack {
                LinearGradient(colors: [.teal, .indigo], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                VStack(spacing: 16) {
                    HStack(spacing: 16) {
                        RecordWidgetView(snap: snap, wide: false).padding(16).frame(width: 158, height: 158)
                            .background(Color.black, in: RoundedRectangle(cornerRadius: 24))
                        RecordWidgetView(snap: nil, wide: false).padding(16).frame(width: 158, height: 158)
                            .background(Color.black, in: RoundedRectangle(cornerRadius: 24))
                    }
                    RecordWidgetView(snap: snap, wide: true).padding(16).frame(width: 332, height: 158)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 24))
                }
            }
        } else if CommandLine.arguments.contains("-demo") {
            PlayerView(m: model).frame(width: Self.demoSize?.width, height: Self.demoSize?.height).onAppear {
                model.loadDemo()
                if CommandLine.arguments.contains("-pill") { model.state = MusicState(provider: .appleMusic) }
                if CommandLine.arguments.contains("-landscape"),
                   let sc = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                    sc.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                }
            }
        } else if model.provider == nil { Onboarding(model: model).task {
            // `-trydemo`: the silent demo at once, for the CI screenshots.
            if CommandLine.arguments.contains("-trydemo") { await model.connect(DemoProvider()) } else { await model.restore() }
        } } else { PlayerView(m: model) }
    }
}

struct Onboarding: View {
    @ObservedObject var model: PlayerModel
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                Text("Lunara").font(.system(size: 44, weight: .thin)).foregroundStyle(.white)
                Text("Your Apple Music songs on a spinning record.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center).padding(.horizontal, 32)
                Button("Connect Apple Music") { Task { await model.connect(AppleMusicProvider()) } }
                    .buttonStyle(.borderedProminent)
                Button("Try it without Apple Music") { Task { await model.connect(DemoProvider()) } }
                    .buttonStyle(.bordered)
                if let e = model.error {
                    Text(e).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center).padding()
                }
            }
        }
    }
}
