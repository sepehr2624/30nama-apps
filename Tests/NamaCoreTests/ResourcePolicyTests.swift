import XCTest
@testable import NamaCore

final class ResourcePolicyTests: XCTestCase {
    private let gib: UInt64 = 1_073_741_824

    func testAutomaticScalesWithMemoryWithoutChipNames() {
        for (ram, budget, downloads) in [(4, 64, 1), (8, 64, 1), (12, 64, 1), (16, 128, 2),
                                         (18, 128, 2), (24, 192, 3), (32, 256, 3), (128, 256, 3)] {
            let policy = ResourcePolicy(memoryBytes: UInt64(ram) * gib)
            XCTAssertEqual(policy.artworkMiB, budget)
            XCTAssertEqual(policy.parallelDownloads, downloads)
            XCTAssertEqual(policy.connectionLimit(playing: false), 4)
            XCTAssertEqual(policy.connectionLimit(playing: true), 1)
            XCTAssertLessThanOrEqual(policy.previewFrames, 40)
        }
    }

    func testUnpluggedAndCharging() {
        let mobile = ResourcePolicy(memoryBytes: 32 * gib, onBattery: true, batteryPercent: 21)
        XCTAssertEqual(mobile.connectionLimit(playing: false), 2)
        XCTAssertFalse(mobile.allowsMotion)
        XCTAssertFalse(mobile.allowsBackgroundVideo)
        XCTAssertEqual(mobile.previewFrames, 12)
        XCTAssertEqual(mobile.parallelDownloads, 1)
        let charging = ResourcePolicy(memoryBytes: 32 * gib, batteryPercent: 5)
        XCTAssertTrue(charging.allowsBackgroundVideo)
        XCTAssertEqual(charging.parallelDownloads, 3)
    }

    func testSafetyLimitsApplyInEveryMode() {
        for mode in ResourceMode.allCases {
            let memory = 16 * gib
            for policy in [ResourcePolicy(memoryBytes: memory, mode: mode, lowPower: true),
                           ResourcePolicy(memoryBytes: memory, mode: mode, hot: true),
                           ResourcePolicy(memoryBytes: memory, mode: mode, onBattery: true, batteryPercent: 20),
                           ResourcePolicy(memoryBytes: memory, mode: mode, pressure: .warning),
                           ResourcePolicy(memoryBytes: memory, mode: mode, pressure: .critical)] {
                XCTAssertLessThanOrEqual(policy.artworkMiB, 64)
                XCTAssertEqual(policy.previewFrames, 0)
                XCTAssertFalse(policy.allowsBackgroundVideo)
                XCTAssertFalse(policy.allowsMotion)
                XCTAssertEqual(policy.parallelDownloads, 1)
                XCTAssertEqual(policy.connectionLimit(playing: false), 1)
            }
        }
        XCTAssertEqual(ResourcePolicy(memoryBytes: 8 * gib, pressure: .critical).artworkMiB, 16)
    }

    func testModesAndManualLimits() {
        let saver = ResourcePolicy(memoryBytes: 8 * gib, mode: .batterySaver)
        XCTAssertEqual(saver.artworkMiB, 32)
        XCTAssertEqual(saver.downloadLimit(manual: 5, playing: true), 5)
        let balanced = ResourcePolicy(memoryBytes: 32 * gib, mode: .balanced)
        XCTAssertEqual(balanced.connectionLimit(playing: false), 2)
        XCTAssertEqual(balanced.artworkMiB, 128)
        XCTAssertFalse(balanced.allowsBackgroundVideo)
        let performance = ResourcePolicy(memoryBytes: 32 * gib, mode: .performance, onBattery: true)
        XCTAssertTrue(performance.allowsBackgroundVideo)
        XCTAssertEqual(performance.downloadLimit(manual: 0, playing: true), 1)
        XCTAssertEqual(performance.downloadLimit(manual: 0, playing: false), 3)
        XCTAssertEqual(performance.downloadLimit(manual: 1, playing: false), 1)
    }
}
