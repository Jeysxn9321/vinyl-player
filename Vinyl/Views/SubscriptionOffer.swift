import SwiftUI
import MusicKit

/// Apple's own Apple Music offer sheet, asked for by the provider and shown by whichever sheet started playback.
@MainActor final class SubscriptionOffer: ObservableObject {
    static let shared = SubscriptionOffer()
    @Published var isPresented = false
    private(set) var options = MusicSubscriptionOffer.Options.default

    func present(_ itemID: String) {
        var o = MusicSubscriptionOffer.Options.default
        o.messageIdentifier = .playMusic
        o.itemID = MusicItemID(itemID)
        options = o
        isPresented = true
    }
}

private struct SubscriptionOfferSheet: ViewModifier {
    @ObservedObject private var offer = SubscriptionOffer.shared
    func body(content: Content) -> some View {
        content.musicSubscriptionOffer(isPresented: $offer.isPresented, options: offer.options)
    }
}

extension View {
    func subscriptionOffer() -> some View { modifier(SubscriptionOfferSheet()) }
}
