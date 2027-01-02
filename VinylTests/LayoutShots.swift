import XCTest
import SwiftUI
@testable import Vinyl

@MainActor final class LayoutShots: XCTestCase {
    func testShots() throws {
        for (w, h) in [(377.0, 640.0), (440, 860), (669, 900), (951, 620), (860, 400), (1180, 790)] {
            do {
                let m = PlayerModel()
                m.loadDemo()
                let host = UIHostingController(rootView: PlayerView(m: m).environment(\.colorScheme, .dark))
                host.safeAreaRegions = []
                let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: w, height: h)
                window.rootViewController = host
                window.windowLevel = .alert + 1
                window.makeKeyAndVisible()
                RunLoop.main.run(until: Date().addingTimeInterval(1.5))
                let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
                try image.pngData()?.write(to: URL(fileURLWithPath: "/tmp/lunara-shots/\(Int(w))x\(Int(h)).png"))
                window.isHidden = true
            }
        }
    }
}
