import XCTest
import MediaPlayer
@testable import MeowPlayer

final class MeowPlayerTests: XCTestCase {
    func testPlazaAppearanceWhitelistAndSanitization() {
        let result = PlazaPrivacy.appearance(from: [
            "coatId": "orange", "pose": "loaf", "headSize": 1.2, "tailLength": 1.4,
            "wateryEyes": true, "weather": "rain", "script": "<script>"
        ])
        XCTAssertEqual(result["coatId"], "orange")
        XCTAssertEqual(result["headSize"], "1.2")
        XCTAssertEqual(result["pose"], "loaf")
        XCTAssertEqual(result["tailLength"], "1.4")
        XCTAssertEqual(result["wateryEyes"], "true")
        XCTAssertNil(result["weather"])
        XCTAssertNil(result["script"])
        XCTAssertEqual(PlazaPrivacy.clean("a\u{0000}b"), "ab")
    }

    func testPlazaStableIdentityHelpers() {
        XCTAssertEqual(PlazaPrivacy.hash("song"), PlazaPrivacy.hash("song"))
        XCTAssertEqual(PlazaPrivacy.catName(for: "stable-user"), PlazaPrivacy.catName(for: "stable-user"))
        XCTAssertFalse(PlazaPrivacy.catName(for: "stable-user").isEmpty)
    }

    func testPlazaPresenceExpiresAfterTwoMinutes() {
        let fresh = PlazaPresence(id: "1", catName: "橘子团子", appearance: [:], trackTitle: "", artist: "", isPlaying: false, trackHash: "", lastSeenAt: Date().addingTimeInterval(-119), isSelf: false)
        let expired = PlazaPresence(id: "2", catName: "奶油布丁", appearance: [:], trackTitle: "", artist: "", isPlaying: false, trackHash: "", lastSeenAt: Date().addingTimeInterval(-121), isSelf: false)
        XCTAssertTrue(fresh.isFresh)
        XCTAssertFalse(expired.isFresh)
    }

    func testOwnPlazaCatIsIdentifiable() {
        let own = PlazaPresence(id: "self", catName: "橘子团子", appearance: [:], trackTitle: "", artist: "", isPlaying: false, trackHash: "", lastSeenAt: Date(), isSelf: true)
        XCTAssertTrue(own.isSelf)
        XCTAssertEqual(own.bridgeObject["isSelf"] as? Bool, true)
    }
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
