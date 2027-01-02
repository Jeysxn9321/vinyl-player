import UIKit
import SwiftUI
import Combine
import WatchConnectivity

/// The iPhone end of the watch app: answers its requests and pushes what is playing.
/// A request may launch the app in the background with no UI, so this restores Apple Music itself.
@MainActor final class WatchLink: NSObject {
    static let shared = WatchLink()
    private static let openPhone = String(localized: "Open Lunara on your iPhone.")
    private var bag: AnyCancellable?
    private var sent: WatchState?
    private var coverCache: (image: UIImage, data: Data?)?
    private var model: PlayerModel { PlayerModel.shared }

    func activate() {
        guard WCSession.isSupported(), bag == nil else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        bag = model.objectWillChange
            .throttle(for: .milliseconds(300), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in Task { @MainActor in self?.push() } }
    }

    private func push() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let state = currentState()
        // Before the silent reconnect there is nothing to say; a disconnect is news only after a connection.
        guard state.connected || sent?.connected == true, !state.isSame(as: sent),
              let message = WatchWire.message(WatchReply.state(state)) else { return }
        do {
            try session.updateApplicationContext(message)
            sent = state
        } catch { }
    }

    private func resend() {
        sent = nil
        push()
    }

    private func currentState() -> WatchState {
        guard model.provider != nil, !model.isDemo else { return WatchState() }   // the demo stays on the phone
        var s = WatchState(connected: true)
        guard let track = model.state.track else { return s }
        s.title = track.title
        s.artist = track.artist
        s.isPlaying = model.state.isPlaying
        s.duration = track.duration
        if s.isPlaying { s.start = Date().addingTimeInterval(-model.state.progress) }
        var r: CGFloat = 0.1, g: CGFloat = 0.1, b: CGFloat = 0.1, a: CGFloat = 0
        UIColor(model.tint).getRed(&r, green: &g, blue: &b, alpha: &a)
        s.tintR = Double(min(1, r * 3.5))
        s.tintG = Double(min(1, g * 3.5))
        s.tintB = Double(min(1, b * 3.5))
        s.cover = model.trackCover.flatMap { thumbnail($0) }
        return s
    }

    /// At most 240 px (the record's label is half the watch's screen), and never more than 24 KB: a message has a limit.
    private func thumbnail(_ image: UIImage) -> Data? {
        if let c = coverCache, c.image === image { return c.data }
        let side: CGFloat = 240
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let w = max(image.size.width, 1), h = max(image.size.height, 1)
        let k = side / min(w, h)
        let rect = CGRect(x: (side - w * k) / 2, y: (side - h * k) / 2, width: w * k, height: h * k)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let square = renderer.image { _ in image.draw(in: rect) }
        let data = [0.7, 0.5, 0.3, 0.1].lazy.compactMap { square.jpegData(compressionQuality: $0) }.first { $0.count <= 24_000 }
        coverCache = (image, data)
        return data
    }

    private func answer(_ request: WatchRequest?) async -> WatchReply {
        guard let request else { return .failed(String(localized: "Update Lunara on your iPhone and watch.")) }
        let background = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
        defer { UIApplication.shared.endBackgroundTask(background) }
        await model.restore(background: true)   // does nothing when already connected
        guard let am = model.appleMusic else { return .state(WatchState()) }
        // Just restored: give the player a moment to report.
        for _ in 0..<10 where model.state.provider == nil { await settle(100) }

        switch request {
        case .state:
            return .state(currentState())
        case .command(let c):
            switch c {
            case .play: await am.play()
            case .pause: await am.pause()
            case .next: await am.next()
            case .previous: await am.previous()
            }
            await settle(500)
            return .state(currentState())
        case .play(let id, let kind):
            if let e = await am.playRemote(id: id, kind: kind) {
                return .failed(e == AppleMusicProvider.offered ? Self.openPhone : e)
            }
            await settle(700)
            return .state(currentState())
        case .library:
            return .library(await library(am).fitted())
        case .search(let term):
            guard let found = try? await am.searchAll(term) else { return .failed(String(localized: "Search failed.")) }
            let albums = found.albums.prefix(15).map {
                WatchItem(id: $0.id, kind: .album, title: $0.title, subtitle: $0.artist, art: WatchItem.web($0.imageURL))
            }
            let songs = found.songs.prefix(15).map {
                WatchItem(id: $0.id, kind: .song, title: $0.title, subtitle: $0.artist, art: WatchItem.web($0.imageURL))
            }
            return .results(Array(albums) + Array(songs))
        }
    }

    private func library(_ am: AppleMusicProvider) async -> WatchLibrary {
        let recent = await am.recentlyPlayed()
        let mine = (try? await am.library()) ?? []
        // Library artwork has no web URL: borrow the catalogue cover of the same album when we know it.
        var covers: [String: String] = [:]
        for a in AlbumSuggestions.load()?.library ?? [] where !a.art.isEmpty { covers[a.title + "|" + a.artist] = a.art }
        func row(_ i: AMItem) -> WatchItem {
            let art = WatchItem.web(i.imageURL) ?? (i.isAlbum ? covers[i.name + "|" + i.subtitle] : nil)
            return WatchItem(id: i.id, kind: i.isAlbum ? .album : .playlist, title: i.name, subtitle: i.subtitle, art: art)
        }
        let lists = mine.filter { !$0.isAlbum }.prefix(40).map { row($0) }
        let albums = mine.filter(\.isAlbum).prefix(80).map { row($0) }
        return WatchLibrary(recent: recent.prefix(20).map { row($0) }, library: Array(albums) + Array(lists))
    }

    private func settle(_ milliseconds: UInt64) async {
        try? await Task.sleep(nanoseconds: milliseconds * 1_000_000)
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.resend() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }   // the user switched watches
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.resend() }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let request = WatchWire.decode(WatchRequest.self, from: message)
        Task { @MainActor in
            let reply = await self.answer(request)
            replyHandler(WatchWire.message(reply) ?? [:])
        }
    }
}
