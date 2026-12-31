import Foundation
import Security

/// As with the session, ad-hoc builds have no stable signing identity for Keychain access.
@MainActor
@Observable
final class MacTMDBKey {
    static let shared = MacTMDBKey()
    private(set) var value: String
    private(set) var writeFailed = false

    private static let service = Bundle.main.bundleIdentifier ?? "30nama"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: "tmdb-key"]
    }
    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(service).appendingPathComponent("private/tmdb")
    }

    private init() {
        var data: Data?
        if SessionStore.keychainFits {
            var read = Self.query
            read[kSecReturnData as String] = true
            var item: CFTypeRef?
            if SecItemCopyMatching(read as CFDictionary, &item) == errSecSuccess { data = item as? Data }
        } else {
            data = try? Data(contentsOf: Self.file)
        }
        // Existing keys stay untouched until the user edits the setting.
        value = data.flatMap { String(data: $0, encoding: .utf8) } ?? UserDefaults.standard.string(forKey: "tmdbKey") ?? ""
    }

    func set(_ text: String) {
        guard text != value else { return }
        guard Self.save(text) else { writeFailed = true; return }
        writeFailed = false
        value = text
        UserDefaults.standard.removeObject(forKey: "tmdbKey")
    }

    private static func save(_ text: String) -> Bool {
        let data = Data(text.utf8)
        if !SessionStore.keychainFits {
            let manager = FileManager.default
            do {
                if text.isEmpty {
                    if manager.fileExists(atPath: file.path) { try manager.removeItem(at: file) }
                } else {
                    try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
                    try data.write(to: file, options: .atomic)
                }
                return true
            } catch { return false }
        }
        if text.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let changes = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}
