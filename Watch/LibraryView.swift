import SwiftUI

struct LibraryView: View {
    @ObservedObject var phone: PhoneLink
    var onPlay: () -> Void
    @State private var query = ""

    var body: some View {
        List {
            if phone.needsPhone {
                Text("Open Lunara on your iPhone.").font(.footnote)
            } else {
                TextField("Search", text: $query)
                    .onSubmit { Task { await phone.search(query) } }
                if let note = phone.note { Text(note).font(.footnote).foregroundStyle(.orange) }
                if phone.searching { ProgressView() }
                if query.isEmpty {
                    section(String(localized: "Recently played"), phone.library.recent)
                    section(String(localized: "Library"), phone.library.library)
                } else {
                    section(String(localized: "Albums"), phone.results.filter { $0.kind == .album })
                    section(String(localized: "Songs"), phone.results.filter { $0.kind == .song })
                }
            }
        }
        .task { await phone.loadLibrary() }
    }

    @ViewBuilder private func section(_ title: String, _ items: [WatchItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    Button {
                        phone.play(item)
                        onPlay()
                    } label: {
                        row(item)
                    }
                }
            }
        }
    }

    private func row(_ item: WatchItem) -> some View {
        HStack(spacing: 8) {
            AsyncImage(url: item.art.flatMap { URL(string: $0) }) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    Color(white: 0.2)
                    Image(systemName: "opticaldisc").foregroundStyle(.secondary)
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.footnote).lineLimit(1)
                Text(item.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}
