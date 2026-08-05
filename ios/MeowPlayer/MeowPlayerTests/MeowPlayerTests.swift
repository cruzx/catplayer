import XCTest
import MediaPlayer
@testable import MeowPlayer

final class MeowPlayerTests: XCTestCase {
    func testTimeFormatting() {
        XCTAssertEqual(TimeDisplay.string(0), "0:00")
        XCTAssertEqual(TimeDisplay.string(65.9), "1:05")
        XCTAssertEqual(TimeDisplay.string(.nan), "0:00")
    }

    @MainActor
    func testPlaybackStateMapping() {
        XCTAssertEqual(MusicPlayerStore.mapPlaybackState(.playing), .playing)
        XCTAssertEqual(MusicPlayerStore.mapPlaybackState(.paused), .paused)
        XCTAssertEqual(MusicPlayerStore.mapPlaybackState(.interrupted), .interrupted)
        XCTAssertEqual(MusicPlayerStore.mapPlaybackState(.stopped), .stopped)
    }

    @MainActor
    func testPetStateRoundTrip() throws {
        let suite = "MeowPlayerTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let store = PetStateStore(defaults: defaults)
        store.save(jsonObject: ["schema": "meow-player/pet-state@1", "parameters": ["seed": 42]])
        let object = try XCTUnwrap(store.jsonObject as? [String: Any])
        XCTAssertEqual(object["schema"] as? String, "meow-player/pet-state@1")
    }
}
