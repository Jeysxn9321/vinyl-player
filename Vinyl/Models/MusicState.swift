import Foundation
import UIKit

enum ProviderKind: String { case appleMusic, demo }

struct Track: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var artworkURL: URL?
    var duration: TimeInterval
}

enum RepeatMode: String { case off, all, one
    var next: RepeatMode { self == .off ? .all : (self == .all ? .one : .off) }
}

/// Shuffle and repeat, kept between launches.
enum PlayModes {
    static let shuffleKey = "mode.shuffle", repeatKey = "mode.repeat"
    static var shuffle: Bool {
        get { UserDefaults.standard.bool(forKey: shuffleKey) }
        set { UserDefaults.standard.set(newValue, forKey: shuffleKey) }
    }
    static var repeatMode: RepeatMode {
        get { RepeatMode(rawValue: UserDefaults.standard.string(forKey: repeatKey) ?? "") ?? .off }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: repeatKey) }
    }
}

struct MusicState: Equatable {
    var shuffle = false
    var repeatMode = RepeatMode.off
    var track: Track?
    var isPlaying = false
    var progress: TimeInterval = 0
    var provider: ProviderKind?
}

@MainActor protocol MusicProvider: AnyObject {
    var kind: ProviderKind { get }
    var onState: ((MusicState) -> Void)? { get set }
    func authorize() async throws
    func disconnect()
    func play() async
    func pause() async
    func next() async
    func previous() async
    func seek(to: TimeInterval) async
    func setShuffle(_ on: Bool) async
    func setRepeat(_ mode: RepeatMode) async
}

enum MusicError: LocalizedError {
    case denied, unavailable
    var errorDescription: String? {
        switch self {
        case .denied: return String(localized: "Access was denied.")
        case .unavailable: return String(localized: "Not available.")
        }
    }
}
