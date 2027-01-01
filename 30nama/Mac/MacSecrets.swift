import Foundation
import Security

/// Choose once per process. Never probe an old Keychain item to decide where to store a secret.
enum MacSecrets {
    // Guest QA still constructs download and service objects, even without signing in.
    private static let isolatedGuest = ReadOnly.isOn && ProcessInfo.processInfo.environment["NAMA_GUEST"] == "1"

    private enum Store {
        case local(LocalSecretFiles)
        case keychain(String)
    }

    private static let store: Store? = {
        guard !isolatedGuest, let bundle = Bundle.main.bundleIdentifier, !bundle.isEmpty else { return nil }
        var code: SecCode?
        var fixed: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &fixed) == errSecSuccess, let fixed,
              SecCodeCopySigningInformation(fixed, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let signing = info as? [String: Any] else { return nil }
        if let team = signing[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty {
            return .keychain(bundle + ".team." + team)
        }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = base.appendingPathComponent(bundle + ".credentials", isDirectory: true)
        return .local(LocalSecretFiles(directory: folder))
    }()

    private static func query(_ account: String, service: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String) -> String? {
        guard let store else { return nil }
        if case .local(let files) = store { return files.read(account) }
        guard case .keychain(let service) = store else { return nil }
        var request = query(account, service: service)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ text: String?, account: String) -> Bool {
        guard let store else { return false }
        if case .local(let files) = store { return files.write(text, account: account) }
        guard case .keychain(let service) = store else { return false }
        let request = query(account, service: service)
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
