import SwiftUI
import UIKit

/// The app icon, chosen in Settings. Hidden where iOS does not allow another one.
struct IconSection: View {
    private struct Choice: Identifiable {
        var id: String
        var icon: String?        // nil: the default icon
        var name: String
    }
    private let choices = [
        Choice(id: "Default", icon: nil, name: String(localized: "Red")),
        Choice(id: "Gold", icon: "AppIcon-Gold", name: String(localized: "Gold")),
        Choice(id: "Blue", icon: "AppIcon-Blue", name: String(localized: "Blue")),
        Choice(id: "Violet", icon: "AppIcon-Violet", name: String(localized: "Violet")),
        Choice(id: "Mono", icon: "AppIcon-Mono", name: String(localized: "Mono")),
    ]
    @State private var current = UIApplication.shared.alternateIconName

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons {
            Section("App icon") {
                HStack(spacing: 0) {
                    ForEach(choices) { button($0) }
                }
            }
        }
    }

    private func button(_ c: Choice) -> some View {
        let on = current == c.icon
        return Button { choose(c.icon) } label: {
            Image("IconPreview-" + c.id).resizable().scaledToFit()
                .frame(width: 46, height: 46)
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(on ? Color.white : Color.clear, lineWidth: 2))
                .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func choose(_ icon: String?) {
        guard icon != current else { return }
        Task { @MainActor in
            do {
                try await UIApplication.shared.setAlternateIconName(icon)
                current = icon
            } catch { }   // the ring stays on the icon still in use
        }
    }
}
