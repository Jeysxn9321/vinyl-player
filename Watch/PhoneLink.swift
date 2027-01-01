import Foundation
import Combine
import WatchConnectivity

/// The watch end: MusicKit's players do not exist here, so everything is asked of the iPhone app.
@MainActor final class PhoneLink: NSObject, ObservableObject {
    @Published var state: WatchState?
    @Published var unreachable = false
    @Published var library = WatchLibrary()
    @Published var results: [WatchItem] = []
    @Published var searching = false
    @Published var note: String?

    /// The phone cannot be reached, or Apple Music is not connected there.
    var needsPhone: Bool { unreachable || state?.connected == false }

    func activate() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func refresh() async { _ = await send(.state) }

    func command(_ c: WatchCommand) {
        if c == .play { state?.isPlaying = true }
        if c == .pause { state?.isPlaying = false }
        Task { _ = await send(.command(c)) }
    }

    func play(_ item: WatchItem) {
        note = nil
        Task { _ = await send(.play(id: item.id, kind: item.kind)) }
    }

    func loadLibrary() async {
        if case .library(let l)? = await send(.library) { library = l }
    }

    func search(_ text: String) async {
        let term = text.trimmingCharacters(in: .whitespaces)
        results = []
        guard term.count >= 2 else { return }
        searching = true
        defer { searching = false }
        if case .results(let r)? = await send(.search(term)) {
            results = r
            if r.isEmpty { note = String(localized: "Nothing found.") }
        }
    }

    private func send(_ request: WatchRequest) async -> WatchReply? {
        // Activation takes a moment after launch.
        for _ in 0..<20 where WCSession.default.activationState != .activated {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard WCSession.default.activationState == .activated else { unreachable = true; return nil }
        let reply = await Self.exchange(request)
        unreachable = reply == nil
        if case .state(let s)? = reply { state = s; note = nil }
        if case .failed(let why)? = reply { note = why }
        return reply
    }

    private nonisolated static func exchange(_ request: WatchRequest) async -> WatchReply? {
        guard let message = WatchWire.message(request) else { return nil }
        return await withCheckedContinuation { (c: CheckedContinuation<WatchReply?, Never>) in
            WCSession.default.sendMessage(message, replyHandler: { answer in
                c.resume(returning: WatchWire.decode(WatchReply.self, from: answer))
            }, errorHandler: { _ in
                c.resume(returning: nil)
            })
        }
    }

    private func receive(_ reply: WatchReply?) {
        if case .state(let s)? = reply { state = s; unreachable = false }
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let reply = WatchWire.decode(WatchReply.self, from: session.receivedApplicationContext)
        Task { @MainActor in
            if self.state == nil { self.receive(reply) }
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let reply = WatchWire.decode(WatchReply.self, from: applicationContext)
        Task { @MainActor in self.receive(reply) }
    }
}
