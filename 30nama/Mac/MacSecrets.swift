import Foundation
import Security

/// The independent app has its own Keychain namespace, including for local builds.
enum MacSecrets {
    // Guest QA still constructs download and service objects, even without signing in.
    private static let isolatedGuest = ReadOnly.isOn && ProcessInfo.processInfo.environment["NAMA_GUEST"] == "1"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Bundle.main.bundleIdentifier ?? "org.cinemamac.local.mac",
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String) -> String? {
        guard !isolatedGuest else { return nil }
        var request = query(account)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ text: String?, account: String) -> Bool {
        guard !isolatedGuest else { return false }
        let request = query(account)
        guard let text, !text.isEmpty else {
            let status = SecItemDelete(request as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let changes = [kSecValueData as String: Data(text.utf8)]
        let status = SecItemUpdate(request as CFDictionary, changes as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var item = request
        item[kSecValueData as String] = Data(text.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

@MainActor @Observable
final class MacServiceKey {
    static let tmdb = MacServiceKey("tmdb-key")
    static let subsource = MacServiceKey("subsource-key")
    static let gemini = MacServiceKey("gemini-key")
    private let account: String
    private(set) var value: String
    private(set) var writeFailed = false

    private init(_ account: String) {
        self.account = account
        value = MacSecrets.read(account) ?? ""
    }

    func set(_ text: String) {
        guard text != value else { return }
        writeFailed = !MacSecrets.write(text, account: account)
        if !writeFailed { value = text }
    }
}
