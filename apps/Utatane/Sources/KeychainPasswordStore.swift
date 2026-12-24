import Foundation
import Security

struct KeychainPasswordStore: Sendable {
    static let ai = Self(service: "dev.utatane.app.ai-provider")
    static let mail = Self(service: "dev.utatane.app.mail")

    let service: String

    func key(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func load(account: String = "default") -> String {
        var query = key(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    @discardableResult
    func save(_ value: String, account: String = "default") -> Bool {
        let key = key(account: account)
        if value.isEmpty {
            let status = SecItemDelete(key as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insertion = key
            insertion[kSecValueData as String] = Data(value.utf8)
            return SecItemAdd(insertion as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
}
