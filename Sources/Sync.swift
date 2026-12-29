import Foundation
import Security

/// Wysyła serie do pliku serie.json na gałęzi „serie". Klucz GitHub leży tylko w pęku kluczy telefonu.
final class Sync: ObservableObject {
    @Published var status = "Wyłączone"
    @Published var hasKey = false
    var note: (String) -> Void = { _ in }

    private let address = "https://api.github.com/repos/n48biz2-stack/pager/contents/serie.json"
    private let flag = "doWyslania"
    private var due: Date?
    private var busy = false
    private var changes = 0

    init() {
        hasKey = Self.key() != nil
        if hasKey { status = "Włączone" }
        if UserDefaults.standard.bool(forKey: flag) { due = Date() }
    }

    func changed() {
        changes += 1
        UserDefaults.standard.set(true, forKey: flag)
        due = Date().addingTimeInterval(10)   // chwila na „cofnij serię"
    }

    func setKey(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(Self.query as CFDictionary)
        guard !clean.isEmpty else { hasKey = false; status = "Wyłączone"; return }
        var q = Self.query
        q[kSecValueData as String] = Data(clean.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        hasKey = SecItemAdd(q as CFDictionary, nil) == errSecSuccess
        status = hasKey ? "Wysyłam…" : "Nie udało się zapisać klucza"
        changed()
        due = Date()
    }

    func tick(_ lines: [String]) {
        guard hasKey, !busy, let d = due, Date() >= d, let key = Self.key() else { return }
        busy = true
        let body = Export.json(lines), started = changes
        Task {
            do {
                try await Self.put(body, address, key)
                await done(nil, started)
            } catch { await done(error, started) }
        }
    }

    @MainActor private func done(_ error: Error?, _ started: Int) {
        busy = false
        if let error {
            status = "Błąd: \(error.localizedDescription)"
            note("WYSYŁKA nieudana: \(error.localizedDescription)")
            due = Date().addingTimeInterval(60)
            return
        }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        status = "Wysłane o \(f.string(from: Date()))"
        note("WYSŁANE serie do widżetu")
        if started == changes { due = nil; UserDefaults.standard.set(false, forKey: flag) }
    }

    private static func put(_ body: String, _ address: String, _ key: String) async throws {
        func call(_ url: String, _ method: String, _ data: Data?) async throws -> (Int, [String: Any]) {
            var r = URLRequest(url: URL(string: url)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            r.httpMethod = method
            r.httpBody = data
            r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (d, res) = try await URLSession.shared.data(for: r)
            return ((res as? HTTPURLResponse)?.statusCode ?? 0, (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:])
        }
        func fail(_ code: Int) -> NSError {
            let why = [401: "zły albo wygasły klucz", 403: "klucz bez prawa zapisu", 404: "klucz nie widzi repozytorium pager", 409: "konflikt, spróbuję ponownie"][code] ?? "GitHub odpowiedział \(code)"
            return NSError(domain: "Pager", code: code, userInfo: [NSLocalizedDescriptionKey: why])
        }
        let (code, old) = try await call(address + "?ref=serie", "GET", nil)
        guard code == 200 || code == 404 else { throw fail(code) }
        // Stały podpis zamiast nazwiska i e-maila z konta.
        let who = ["name": "Pager", "email": "pager@users.noreply.github.com"]
        var json: [String: Any] = ["message": "serie", "branch": "serie", "content": Data(body.utf8).base64EncodedString(), "committer": who, "author": who]
        if let sha = old["sha"] as? String { json["sha"] = sha }
        let (put, _) = try await call(address, "PUT", try JSONSerialization.data(withJSONObject: json))
        guard put == 200 || put == 201 else { throw fail(put) }
    }

    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "pl.nb.pager.github", kSecAttrAccount as String: "serie"]
    private static func key() -> String? {
        var q = query, out: AnyObject?
        q[kSecReturnData as String] = true
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}
