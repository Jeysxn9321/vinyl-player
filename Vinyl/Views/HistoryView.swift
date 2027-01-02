import SwiftUI

/// The Settings row. `-history` (with `-demo`) also opens the screen by itself, for screenshots.
struct HistoryLink: View {
    @ObservedObject var m: PlayerModel
    @State private var launched = false

    var body: some View {
        NavigationLink { HistoryView(m: m) } label: { Label("Listening history", systemImage: "clock.arrow.circlepath") }
            .sheet(isPresented: $launched) { NavigationStack { HistoryView(m: m) }.preferredColorScheme(.dark) }
            .task {
                guard CommandLine.arguments.contains("-history") else { return }
                // The settings sheet must have arrived before another one can go on top.
                try? await Task.sleep(nanoseconds: 800_000_000)
                launched = true
            }
    }
}

struct HistoryView: View {
    @ObservedObject var m: PlayerModel
    @ObservedObject private var history = ListeningHistory.shared
    @AppStorage(ListeningHistory.enabledKey) private var on = true
    @State private var range = HistoryRange.week
    @State private var confirming = false
    @State private var opened: CatalogTarget?

    private var plays: [PlayRecord] {
        CommandLine.arguments.contains("-demo") ? HistorySample.plays() : history.plays
    }

    var body: some View {
        let stats = HistoryStats(plays, range: range)
        List {
            Section {
                Picker("Period", selection: $range) {
                    Text("Week").tag(HistoryRange.week)
                    Text("Month").tag(HistoryRange.month)
                    Text("All").tag(HistoryRange.all)
                }.pickerStyle(.segmented)
            }
            if stats.songs == 0 {
                Text("Nothing yet. Play a record and it appears here.").foregroundStyle(.secondary)
            } else {
                summary(stats)
                records(stats.records)
                artists(stats.artists)
                recent(stats.recent)
            }
            options
        }
        .navigationTitle("Listening history").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $opened) { CatalogView(m: m, target: $0) }
    }

    private func summary(_ stats: HistoryStats) -> some View {
        Section {
            LabeledContent("Time listened", value: Self.time(stats.seconds))
            LabeledContent("Songs", value: String(stats.songs))
        }
    }

    @ViewBuilder private func records(_ list: [HistoryStats.Top]) -> some View {
        if !list.isEmpty {
            Section("Top records") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(list) { record($0) }
                    }.padding(.vertical, 6)
                }
            }
        }
    }

    private func record(_ r: HistoryStats.Top) -> some View {
        Button {
            opened = CatalogTarget(kind: .album, artist: r.artist, album: r.title, songID: r.songID)
        } label: {
            VStack(spacing: 4) {
                HistoryDisc(art: r.art).frame(width: 92, height: 92)
                Text(r.title).font(.caption.bold()).lineLimit(1)
                Text("Plays: \(r.count)").font(.caption2).foregroundStyle(.secondary)
            }.frame(width: 100)
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func artists(_ list: [HistoryStats.Top]) -> some View {
        if !list.isEmpty {
            Section("Top artists") {
                ForEach(list) { a in LabeledContent(a.title, value: String(a.count)) }
            }
        }
    }

    private func recent(_ list: [PlayRecord]) -> some View {
        Section("Recent plays") {
            ForEach(Array(list.enumerated()), id: \.offset) { _, p in
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title).lineLimit(1)
                    Text(p.artist + " · " + p.date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    private var options: some View {
        Section {
            Toggle("Keep a listening history", isOn: $on)
            Button("Erase history", role: .destructive) { confirming = true }
                .disabled(history.plays.isEmpty)
                .confirmationDialog("Erase the listening history?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Erase history", role: .destructive) { history.erase() }
                }
        } footer: {
            Text("Kept on this device only. Counts what is played in Lunara.")
        }
    }

    static func time(_ seconds: Double) -> String {
        let minutes = Int(seconds) / 60
        let h = minutes / 60, min = minutes % 60
        return h > 0 ? String(localized: "\(h) h \(min) min") : String(localized: "\(min) min")
    }
}

/// A small record with the cover as its label.
private struct HistoryDisc: View {
    var art: String?
    @State private var image: UIImage?

    var body: some View {
        CollectionDisc(image: image)
            .task(id: art) {
                guard let art, let u = URL(string: art), u.scheme == "https",
                      let (d, _) = try? await URLSession.shared.data(from: u) else { return }
                image = UIImage(data: d)
            }
    }
}
