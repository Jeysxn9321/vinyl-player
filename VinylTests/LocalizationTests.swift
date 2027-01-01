import XCTest
@testable import Vinyl

final class LocalizationTests: XCTestCase {
    func testFrenchStringsShipWithTheApp() throws {
        let app = Bundle(for: PlayerModel.self)
        let path = try XCTUnwrap(app.path(forResource: "fr", ofType: "lproj"), "no French resources")
        let fr = try XCTUnwrap(Bundle(path: path))
        let expected = [
            "Settings": "Réglages",
            "Nothing playing": "Aucune lecture en cours",
            "Send a report": "Envoyer un rapport",
            "Added to %@": "Ajouté à %@",
            "Lunara collection": "Collection Lunara",
        ]
        for (key, value) in expected {
            XCTAssertEqual(fr.localizedString(forKey: key, value: "missing", table: nil), value, key)
        }
    }
}
