import Foundation
import Security

/// Wspólna pamięć aplikacji i widgetu, tylko w telefonie. Dwie drogi naraz: wspólny folder i pęk kluczy.
/// Darmowe podpisywanie bywa kapryśne, więc zapis idzie obiema, a przy odczycie wygrywa nowszy.
enum BoardStore {
    struct State { var board: Board?; var folder: Bool; var keys: Bool; var code: OSStatus = 0, broken: Data?
        /// Pęk kluczy chwilowo niedostępny, na przykład zaraz po restarcie telefonu.
        var locked: Bool { !folder && code != errSecSuccess && code != errSecItemNotFound }
        var text: String { "folder \(folder ? "tak" : "nie"), klucze \(keys ? "tak" : "nie") (\(code))" } }

    /// Prawdziwe nazwy grup nadaje dopiero podpisanie, więc czytam je z profilu dołączonego do aplikacji.
    private static let profile: [String: Any] = {
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u),
              let a = d.range(of: Data("<?xml".utf8)), let b = d.range(of: Data("</plist>".utf8)),
              let p = try? PropertyListSerialization.propertyList(from: d[a.lowerBound..<b.upperBound], format: nil) as? [String: Any] else { return [:] }
        return p["Entitlements"] as? [String: Any] ?? [:]
    }()

    /// Do kiedy działa podpis aplikacji. Potem trzeba ją wgrać jeszcze raz.
    static let expires: Date? = {
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u),
              let a = d.range(of: Data("<?xml".utf8)), let b = d.range(of: Data("</plist>".utf8)) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: d[a.lowerBound..<b.upperBound], format: nil) as? [String: Any])?["ExpirationDate"] as? Date
    }()

    private static var file: URL? {
        let groups = (profile["com.apple.security.application-groups"] as? [String] ?? []) + ["group.pl.nb.pager"]
        for g in groups { if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: g) { return u.appendingPathComponent("tablica.json") } }
        return nil
    }

    /// Bez nazwy grupy: wpis trafia do pierwszej z listy uprawnień, a tę samą listę dostają przy darmowym podpisie aplikacja i widget.
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "tablica", kSecAttrAccount as String: "stan"]

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d }()

    static func load() -> State {
        var found: [Board] = [], folder = false, keys = false
        if let f = file {
            folder = true
            if let d = try? Data(contentsOf: f), let b = try? decoder.decode(Board.self, from: d) { found.append(b) }
        }
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        let r = SecItemCopyMatching(q as CFDictionary, &out)
        if let d = out as? Data, let b = try? decoder.decode(Board.self, from: d) { keys = true; found.append(b) }
        let unreadable = keys ? nil : out as? Data
        return State(board: found.max { $0.at < $1.at }, folder: folder, keys: keys, code: r, broken: unreadable)
    }

    @discardableResult static func save(_ b: Board) -> Bool {
        guard let d = try? encoder.encode(b) else { return false }
        var ok = false
        if let f = file, (try? d.write(to: f, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil { ok = true }
        var r = SecItemUpdate(query as CFDictionary, [kSecValueData as String: d] as CFDictionary)
        if r == errSecItemNotFound {
            var n = query
            n[kSecValueData as String] = d
            n[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            r = SecItemAdd(n as CFDictionary, nil)
        }
        if r == errSecSuccess { ok = true }
        return ok
    }
}
