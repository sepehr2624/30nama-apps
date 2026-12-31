import XCTest
@testable import NamaCore

final class LocalMediaTests: XCTestCase {
    func testContinuousSubtitleScaleAndLegacySizes() {
        XCTAssertEqual(SubtitleScale.size(percent: 0, height: 1080), 1)
        XCTAssertEqual(SubtitleScale.size(percent: 100, height: 1080), 54)
        XCTAssertEqual(SubtitleScale.size(percent: 0, height: 540), 1)
        for point in [38, 46, 54] {
            let percent = SubtitleScale.percent(points: point, fallback: 46)
            XCTAssertEqual(SubtitleScale.size(percent: percent, height: 1080), Double(point), accuracy: 0.27)
        }
        XCTAssertEqual(SubtitleScale.percent(points: 0, fallback: 46), SubtitleScale.percent(points: 46, fallback: 38))
        for n in 1...100 {
            XCTAssertGreaterThan(SubtitleScale.size(percent: n, height: 1080), SubtitleScale.size(percent: n - 1, height: 1080))
        }
    }

    private func workspace() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testPersonalMediaHasNoCatalogueLookup() {
        XCTAssertFalse(LocalMedia.canLookUp(id: -42, local: false))
        XCTAssertFalse(LocalMedia.canLookUp(id: 42, local: true))
        XCTAssertTrue(LocalMedia.canLookUp(id: 42, local: false))
    }

    func testForkHasNoUpstreamUpdateAuthority() {
        XCTAssertEqual(MacRelease.feed.path, "/repos/sepehr2624/30nama-apps/releases")
        XCTAssertFalse(UpdateSignature.configured)
    }

    func testDuplicateSubtitleNeverReplacesTheOriginal() throws {
        let url = try workspace().appendingPathComponent("Film.fa.srt")
        let old = Data("user edit".utf8)
        try old.write(to: url)
        let first = try XCTUnwrap(LocalMedia.writeSubtitle(Data("first".utf8), to: url))
        let second = try XCTUnwrap(LocalMedia.writeSubtitle(Data("second".utf8), to: url))
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try Data(contentsOf: url), old)
        XCTAssertEqual(try Data(contentsOf: first), Data("first".utf8))
        XCTAssertEqual(try Data(contentsOf: second), Data("second".utf8))
    }

    func testMissingVolumeAndRetryWithoutAnotherTransfer() throws {
        let root = try workspace()
        let missing = root.appendingPathComponent("unavailable", isDirectory: true)
        let selected = LocalMedia.destination(chosen: missing.path, fallback: root)
        XCTAssertEqual(selected.path, missing.path)
        XCTAssertFalse(LocalMedia.available(selected))
        let partial = root.appendingPathComponent("complete.part")
        let bytes = Data(repeating: 42, count: 4096)
        try bytes.write(to: partial)
        XCTAssertThrowsError(try LocalMedia.finish(partial, name: "film.mov", folder: selected))
        XCTAssertEqual(try Data(contentsOf: partial), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("film.mov").path))
        try FileManager.default.createDirectory(at: selected, withIntermediateDirectories: false)
        let original = selected.appendingPathComponent("film.mov")
        try Data([0]).write(to: original)
        let target = try LocalMedia.finish(partial, name: "film.mov", folder: selected)
        XCTAssertEqual(try Data(contentsOf: original), Data([0]))
        XCTAssertEqual(try Data(contentsOf: target), bytes)
    }

    func testLocalSubtitleLimit() throws {
        let url = try workspace().appendingPathComponent("test.vtt")
        try Data(repeating: 32, count: SubtitleInput.limit).write(to: url)
        XCTAssertEqual(SubtitleInput.local(url)?.count, SubtitleInput.limit)
        let oversized = Data(repeating: 32, count: SubtitleInput.limit + 1)
        try oversized.write(to: url)
        XCTAssertNil(SubtitleInput.local(url))
        XCTAssertTrue(Zip.files(in: oversized).isEmpty)
        XCTAssertNil(LocalMedia.writeSubtitle(oversized, to: url))
    }

    func testLocalPlaybackSkipsCreditsAndShortStarts() {
        XCTAssertNil(LocalMedia.resume(seconds: 5, duration: 200))
        XCTAssertEqual(LocalMedia.resume(seconds: 193, duration: 200), 193)
        XCTAssertNil(LocalMedia.resume(seconds: 194, duration: 200))
        XCTAssertNil(LocalMedia.resume(seconds: 201, duration: 200))
        XCTAssertNil(LocalMedia.resume(seconds: .nan, duration: 200))
        XCTAssertEqual(LocalMedia.resume(seconds: 27, duration: 0), 27)
    }
}
