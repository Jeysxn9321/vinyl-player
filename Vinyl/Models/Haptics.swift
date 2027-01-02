import UIKit

/// Every vibration of the app goes through here, so that one setting turns them all off.
@MainActor enum Haptics {
    nonisolated static let key = "haptics"
    enum Weight { case light, medium }
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    static func tap(_ weight: Weight = .light) {
        guard on else { return }
        UIImpactFeedbackGenerator(style: weight == .light ? .light : .medium).impactOccurred()
    }

    static func select() {
        guard on else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// The needle landing: a soft heavy knock, then a light one as it settles.
    static func needle() {
        guard on else { return }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 0.7)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90_000_000)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}
