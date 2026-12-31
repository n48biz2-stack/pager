import Foundation
import Security

/// Małe wpisy w pęku kluczy, wspólne dla aplikacji i widgetów. Bez nazwy grupy trafiają do tej, którą oba dostają przy podpisie.
enum Vault {
    private static func query(_ name: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "tablica", kSecAttrAccount as String: name] }

    static func read<T: Decodable>(_ name: String, _ type: T.Type) -> T? {
        var q = query(name), out: CFTypeRef?
        q[kSecReturnData as String] = true
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }

    @discardableResult static func write<T: Encodable>(_ name: String, _ value: T) -> Bool {
        guard let d = try? JSONEncoder().encode(value) else { return false }
        var r = SecItemUpdate(query(name) as CFDictionary, [kSecValueData as String: d] as CFDictionary)
        if r == errSecItemNotFound {
            var n = query(name)
            n[kSecValueData as String] = d
            n[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            r = SecItemAdd(n as CFDictionary, nil)
        }
        return r == errSecSuccess
    }
}
