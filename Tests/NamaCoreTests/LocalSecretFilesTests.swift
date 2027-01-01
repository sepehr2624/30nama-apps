#if os(macOS)
import XCTest
@testable import NamaCore

final class LocalSecretFilesTests: XCTestCase {
    private var root: URL!
    private var store: LocalSecretFiles!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        store = LocalSecretFiles(directory: root.appendingPathComponent("credentials"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testRelaunchUpdateAndDelete() throws {
        let names = ["session-token", "tmdb-key", "subsource-key", "gemini-key", "download." + UUID().uuidString]
        XCTAssertNil(store.read("session-token"))
        XCTAssertTrue(store.write(nil, account: "session-token"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.directory.path))
        for name in names {
            XCTAssertTrue(store.write("test-" + name, account: name))
        }
        let reopened = LocalSecretFiles(directory: store.directory)
        for name in names {
            XCTAssertEqual(reopened.read(name), "test-" + name)
            XCTAssertTrue(reopened.write("آزمون", account: name))
            XCTAssertEqual(store.read(name), "آزمون")
            XCTAssertTrue(store.write("", account: name))
            XCTAssertNil(reopened.read(name))
            XCTAssertTrue(store.write(nil, account: name))
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.directory.path), [])
    }

    func testPermissionsAndOversizedReplacement() throws {
        let key = "tmdb-key"
        let path = store.directory.appendingPathComponent(key).path
        XCTAssertTrue(store.write("test", account: key))
        let fm = FileManager.default
        XCTAssertEqual(try fm.attributesOfItem(atPath: store.directory.path)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(try fm.attributesOfItem(atPath: path)[.posixPermissions] as? Int, 0o600)
        XCTAssertFalse(store.write(String(repeating: "q", count: 65537), account: key))
        XCTAssertEqual(store.read(key), "test")
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        XCTAssertNil(store.read(key))
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.directory.path)
        XCTAssertNil(store.read(key))
        XCTAssertFalse(store.write("other", account: key))
        XCTAssertFalse(store.write(nil, account: key))
    }

    func testInvalidNamesAndLinksNeverRedirectSecrets() throws {
        for invalid in ["", "..", "../test", "download.../test", "download.", "unrecognized"] {
            XCTAssertFalse(store.write("test", account: invalid))
            XCTAssertNil(store.read(invalid))
        }
        let fm = FileManager.default
        XCTAssertTrue(store.write("original", account: "gemini-key"))
        let original = store.directory.appendingPathComponent("gemini-key")
        let link = store.directory.appendingPathComponent("session-token")
        try fm.createSymbolicLink(at: link, withDestinationURL: original)
        XCTAssertNil(store.read("session-token"))
        XCTAssertTrue(store.write("new", account: "session-token"))
        XCTAssertEqual(store.read("gemini-key"), "original")
        let alias = root.appendingPathComponent("alias")
        try fm.createSymbolicLink(at: alias, withDestinationURL: store.directory)
        let other = LocalSecretFiles(directory: alias)
        XCTAssertNil(other.read("gemini-key"))
        XCTAssertFalse(other.write("new", account: "gemini-key"))
        XCTAssertFalse(other.write(nil, account: "gemini-key"))
        XCTAssertEqual(store.read("gemini-key"), "original")
    }
}
#endif
