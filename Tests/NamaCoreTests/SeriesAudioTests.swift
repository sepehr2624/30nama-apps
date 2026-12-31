import XCTest
@testable import NamaCore

final class SeriesAudioTests: XCTestCase {
    private final class MemoryDefaults: UserDefaults {
        var values: [String: Any] = [:]
        override func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
        override func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    func testMetadataAcrossPlayers() {
        for tag in ["eng", "en", "en-US", "EN_gb"] {
            XCTAssertEqual(SeriesAudio.code(tag), "en")
        }
        for tag in ["fa", "fas", "per", "fa-IR"] {
            XCTAssertEqual(SeriesAudio.code(tag), "fa")
        }
        XCTAssertEqual(SeriesAudio.code("jpn"), "ja")
        XCTAssertEqual(SeriesAudio.code("und", label: "English Dub"), "en")
        XCTAssertEqual(SeriesAudio.code(nil, label: "دوبله فارسی"), "fa")
        XCTAssertNil(SeriesAudio.code("und", label: "Track 1"))
        XCTAssertNil(SeriesAudio.code("mul"))
        XCTAssertNil(SeriesAudio.code(nil))
    }

    func testSeriesChoiceSurvivesReopenReorderAndMissingLanguage() {
        let defaults = MemoryDefaults()
        defaults.set(["speed": 1.25, "englishOffset": 0.2], forKey: "series.7")
        let first = SeriesAudio(key: "series.7", defaults: defaults)
        XCTAssertNil(first.language)
        first.remember("eng")
        let reopened = SeriesAudio(key: "series.7", defaults: defaults)
        let japanese = PlaybackTrack(id: 1, subtitle: false, name: "Japanese", selected: true, language: "ja")
        let captions = PlaybackTrack(id: 2, subtitle: true, name: "English", language: "en")
        let english = PlaybackTrack(id: 8, subtitle: false, name: "English", language: "en")
        XCTAssertNil(reopened.preferred(in: [japanese, captions]))
        reopened.remember(nil)
        XCTAssertEqual(reopened.preferred(in: [japanese, captions, english]), 8)
        XCTAssertEqual(reopened.language, "en")
        XCTAssertEqual(defaults.dictionary(forKey: first.key)?["speed"] as? Double, 1.25)
        XCTAssertEqual(defaults.dictionary(forKey: first.key)?["englishOffset"] as? Double, 0.2)
        let other = SeriesAudio(key: "series.8", defaults: defaults)
        XCTAssertNil(other.preferred(in: [japanese, english]))
        other.remember("fa")
        reopened.remember("jpn")
        XCTAssertEqual(first.preferred(in: [english, japanese]), 1)
        XCTAssertEqual(other.language, "fa")
    }

    func testAlreadySelectedMixAndExplicitDubLabels() throws {
        let choice = SeriesAudio(key: "series.9", defaults: MemoryDefaults())
        choice.remember("en-US")
        let mixes = [PlaybackTrack(id: 1, subtitle: false, name: "Stereo", language: "en"),
                     PlaybackTrack(id: 3, subtitle: false, name: "Surround", selected: true, language: "en")]
        XCTAssertEqual(choice.preferred(in: mixes), 3)
        var item = StreamResult(try fixture("stream_series")["result"]).items[0]
        item.titleEnglish = "The English Teacher"
        item.titleLocal = nil
        XCTAssertNil(item.versionLanguage)
        item.titleEnglish = "English Dub"
        XCTAssertEqual(item.versionLanguage, "en")
    }
}
