import SwiftUI

@main struct LunaraWatchApp: App {
    @StateObject private var phone = PhoneLink()
    var body: some Scene {
        WindowGroup { RootView(phone: phone) }
    }
}

struct RootView: View {
    @ObservedObject var phone: PhoneLink
    @State private var page = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $page) {
            NowPlayingView(phone: phone).tag(0)
            LibraryView(phone: phone, onPlay: { page = 0 }).tag(1)
        }
        .tabViewStyle(.verticalPage)
        .task(id: scenePhase) {
            // The phone app may be suspended and unable to push, so ask while the watch app is on screen.
            guard scenePhase == .active else { return }
            #if DEBUG
            // pictures of the screen in the simulator, with no phone beside it
            if ProcessInfo.processInfo.arguments.contains("-demo") {
                var demo = WatchState()
                demo.title = "Side A, Track 1"; demo.artist = "The Demo Band"; demo.isPlaying = true; demo.connected = true
                demo.tintR = 0.75; demo.tintG = 0.25; demo.tintB = 0.2
                phone.state = demo
                return
            }
            #endif
            phone.activate()
            while !Task.isCancelled {
                await phone.refresh()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
}
