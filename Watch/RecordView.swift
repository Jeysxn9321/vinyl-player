import SwiftUI
import UIKit

/// The record: black disc, grooves, the cover as centre label. Turns while music plays.
struct RecordView: View {
    var cover: UIImage?
    var tint: Color
    var playing: Bool
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var accumulated = 0.0   // seconds of spin before the current run
    @State private var runStart: Date?
    private let period = 3.6   // seconds per turn, as on the phone
    private var spinning: Bool { playing && !dimmed && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !spinning)) { timeline in
            disc.rotationEffect(angle(timeline.date))
        }
        .overlay { Circle().strokeBorder(tint.opacity(dimmed ? 0.4 : 0.8), lineWidth: 2) }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: spinning, initial: true) { _, on in
            if on {
                runStart = Date()
            } else if let start = runStart {
                accumulated += Date().timeIntervalSince(start)
                runStart = nil
            }
        }
        .accessibilityHidden(true)
    }

    private func angle(_ now: Date) -> Angle {
        let run = runStart.map { now.timeIntervalSince($0) } ?? 0
        let turns = max(0, accumulated + run) / period
        return .degrees(turns.truncatingRemainder(dividingBy: 1) * 360)
    }

    private var disc: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(Color(white: 0.06))
                Circle().inset(by: s * 0.06).stroke(Color.white.opacity(0.14), lineWidth: 0.7)
                Circle().inset(by: s * 0.12).stroke(Color.white.opacity(0.08), lineWidth: 0.7)
                Circle().inset(by: s * 0.18).stroke(Color.white.opacity(0.1), lineWidth: 0.7)
                label.frame(width: s * 0.5, height: s * 0.5).clipShape(Circle())
                Circle().fill(.black).frame(width: s * 0.05, height: s * 0.05)
            }
            .frame(width: s, height: s)
        }
    }

    @ViewBuilder private var label: some View {
        if let cover {
            Image(uiImage: cover).resizable().scaledToFill()
        } else {
            tint
        }
    }
}
