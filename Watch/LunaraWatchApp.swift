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
            phone.activate()
            while !Task.isCancelled {
                await phone.refresh()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
}
