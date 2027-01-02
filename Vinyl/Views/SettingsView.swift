import SwiftUI

enum Pref {
    static let autoHide = "autoHideControls"
    static let tint = "tintVinyl"
    static let lastProvider = "lastProvider"
    static let vinylColor = "vinylColor"
    static let pattern = "vinylPattern"
    static let theme = "appTheme"
    static let fxSheen = "fxSheen"
    static let fxGlow = "fxGlow"
    static let fxDust = "fxDust"
    static let labelStyle = "labelStyle"
    static let labelSize = "labelSize"
}

/// Record colour presets. "auto" follows the artwork tint.
enum VinylColor: String, CaseIterable {
    case auto, black, gold, white, blue, red
    var title: String {
        switch self {
        case .auto: return String(localized: "Auto")
        case .black: return String(localized: "Black")
        case .gold: return String(localized: "Gold")
        case .white: return String(localized: "White")
        case .blue: return String(localized: "Blue")
        case .red: return String(localized: "Red")
        }
    }
    var color: Color? {
        switch self {
        case .auto: return nil
        case .black: return Color(white: 0.05)
        case .gold: return Color(red: 0.55, green: 0.42, blue: 0.12)
        case .white: return Color(white: 0.82)
        case .blue: return Color(red: 0.1, green: 0.2, blue: 0.5)
        case .red: return Color(red: 0.55, green: 0.08, blue: 0.1)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var m: PlayerModel
    @AppStorage(Pref.autoHide) private var autoHide = true
    @AppStorage(Pref.tint) private var tint = true
    @AppStorage(Pref.vinylColor) private var vinylColor = VinylColor.auto.rawValue
    @AppStorage(Pref.pattern) private var pattern = VinylPattern.plain.rawValue
    @AppStorage(Pref.theme) private var theme = AppTheme.auto.rawValue
    @AppStorage(Pref.fxSheen) private var sheen = true
    @AppStorage(Pref.fxGlow) private var glow = false
    @AppStorage(Pref.fxDust) private var dust = false
    @AppStorage(Pref.labelStyle) private var labelStyle = LabelStyle.artwork.rawValue
    @AppStorage(Pref.labelSize) private var labelSize = LabelSize.medium.rawValue
    @AppStorage("art.auto") private var artAuto = ArtworkCenter.autoByDefault
    @AppStorage("art.discogsProxy") private var discogsProxy = ""
    @State private var discogsToken = ""
    @State private var discogsStatus: String?
    @State private var discogsBusy = false
    @State private var discogsConnected = DiscogsProvider.token != nil
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Playback") {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Apple Music")
                            Text(m.appleMusic == nil ? String(localized: "Not connected") : String(localized: "Connected")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if m.appleMusic == nil {
                            Button("Connect") { Task { await m.connect(AppleMusicProvider()); if m.provider != nil { dismiss() } } }.buttonStyle(.bordered)
                        } else {
                            Button("Disconnect", role: .destructive) { m.disconnect(); dismiss() }.buttonStyle(.borderless)
                        }
                    }
                }
                if SharedStore.available {
                    Section { NavigationLink { ShelfView(m: m) } label: { Label("Widget albums", systemImage: "square.grid.2x2") } }
                }
                Section { HistoryLink(m: m) }
                Section("Appearance") {
                    Toggle("Hide controls automatically", isOn: $autoHide)
                    Toggle("Tint the record from the artwork", isOn: $tint)
                        .onChange(of: tint) { _, _ in m.retint() }
                }
                Section("Vinyl colour") {
                    HStack(spacing: 14) {
                        ForEach(VinylColor.allCases, id: \.self) { c in
                            Button { vinylColor = c.rawValue } label: {
                                ZStack {
                                    Circle().fill(c.color ?? Color.clear).frame(width: 34, height: 34)
                                    if c == .auto { Image(systemName: "wand.and.stars").foregroundStyle(.white) }
                                    Circle().stroke(vinylColor == c.rawValue ? Color.white : Color.white.opacity(0.25), lineWidth: vinylColor == c.rawValue ? 3 : 1)
                                        .frame(width: 38, height: 38)
                                }.frame(minWidth: 44, minHeight: 44)
                            }.buttonStyle(.plain).accessibilityLabel(c.title)
                        }
                    }
                }
                Section("Record pattern") {
                    Picker("Pattern", selection: $pattern) {
                        ForEach(VinylPattern.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    }.pickerStyle(.segmented)
                }
                Section("Label") {
                    Picker("Style", selection: $labelStyle) {
                        ForEach(LabelStyle.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    }.pickerStyle(.segmented)
                    Picker("Size", selection: $labelSize) {
                        ForEach(LabelSize.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    }.pickerStyle(.segmented)
                }
                Section {
                    Toggle("Find vinyl artwork online", isOn: $artAuto)
                    if discogsConnected {
                        Label("Discogs connected", systemImage: "checkmark.seal")
                        Button("Disconnect Discogs", role: .destructive) {
                            Keychain.set(nil, DiscogsProvider.tokenKey); discogsConnected = false; discogsStatus = nil
                            NotificationCenter.default.post(name: .discogsChanged, object: nil)
                        }
                    } else {
                        Button { openURL(URL(string: "https://www.discogs.com/settings/developers")!) } label: {
                            Label("Open Discogs to get your token", systemImage: "safari")
                        }
                        SecureField("Paste your Discogs personal token", text: $discogsToken)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button(discogsBusy ? String(localized: "Checking…") : String(localized: "Connect Discogs")) {
                            let t = discogsToken.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !t.isEmpty else { return }
                            discogsBusy = true; discogsStatus = nil
                            Task {
                                let err = await DiscogsProvider.checkToken(t)
                                discogsBusy = false
                                if let err { discogsStatus = err; return }
                                Keychain.set(t, DiscogsProvider.tokenKey); discogsToken = ""; discogsConnected = true
                                NotificationCenter.default.post(name: .discogsChanged, object: nil)
                            }
                        }.disabled(discogsBusy || discogsToken.trimmingCharacters(in: .whitespaces).isEmpty)
                        if let discogsStatus { Text(discogsStatus).foregroundStyle(.orange) }
                    }
                    TextField("Discogs proxy URL (optional)", text: $discogsProxy)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                } header: { Text("Vinyl artwork") } footer: {
                    if discogsConnected {
                        Text("Looks up the album on MusicBrainz, the Cover Art Archive and Discogs when a song plays. Your Discogs token stays in this device's Keychain and is only sent to Discogs. Discogs images are never labelled as verified discs.")
                    } else {
                        Text("Looks up the album on MusicBrainz and the Cover Art Archive when a song plays. Discogs is off until you sign in at discogs.com, create a personal access token (Settings, Developers) and paste it here. The app ships no key: your token stays in this device's Keychain and is only sent to Discogs. Or use your own proxy (backend/discogs-proxy). Discogs images are never labelled as verified discs.")
                    }
                }
                Section("Effects") {
                    Toggle("Light sheen", isOn: $sheen)
                    Toggle("Glow", isOn: $glow)
                    Toggle("Scratches and dust", isOn: $dust)
                }
                Section("Theme") {
                    Picker("Background", selection: $theme) {
                        ForEach(AppTheme.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    }
                }
                IconSection()
                helpAndAbout
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var helpAndAbout: some View {
        Section {
            Button { sendReport() } label: { Label("Send a report", systemImage: "square.and.arrow.up") }
        } header: { Text("Help") } footer: {
            Text("Holds only technical details of crashes, and nothing you watched or listened to. Nothing is sent unless you share it.")
        }
        Section("About") {
            Text("Apple Music plays only what you start in this app.")
                .font(.footnote).foregroundStyle(.secondary)
            Link("Privacy policy", destination: URL(string: "https://jeysxn9321.github.io/vinyl-player/privacy.html")!)
            // Wording required by the Discogs API terms of use.
            Text("This application uses Discogs' API but is not affiliated with, sponsored or endorsed by Discogs. 'Discogs' is a trademark of Zink Media, LLC.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    /// The share sheet goes on top of this sheet.
    private func sendReport() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        if let top { CrashReports.share(from: top, source: nil) }
    }
}

extension Notification.Name { static let discogsChanged = Notification.Name("lunara.discogsChanged") }
