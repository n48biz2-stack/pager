import SwiftUI
import UniformTypeIdentifiers

/// Kopia wszystkiego, co jest w Pagerze: jeden plik dziennie w folderze wybranym w aplikacji Pliki, na przykład w iCloud Drive.
struct Backup: Codable {
    var version = 1, made = Date()
    var sets: [String] = [], lista: Lista?, board: Board?, reminders: [Reminder]?, wrist: [String: Bool]?, spec: Data?

    static let keep = 14
    private static let mark = "folderKopii", last = "ostatniaKopia"

    static var folder: URL? {
        guard let d = UserDefaults.standard.data(forKey: mark) else { return nil }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: d, bookmarkDataIsStale: &stale) else { return nil }
        if stale { choose(u) }
        return u
    }
    static var lastDate: Date? { UserDefaults.standard.object(forKey: last) as? Date }

    @discardableResult static func choose(_ u: URL) -> Bool {
        let open = u.startAccessingSecurityScopedResource()
        defer { if open { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? u.bookmarkData() else { return false }
        UserDefaults.standard.set(d, forKey: mark)
        return true
    }

    /// Najpierw nowy plik i sprawdzenie, że da się go odczytać, dopiero potem usuwanie starych.
    func save() throws {
        guard let dir = Self.folder else { throw CocoaError(.fileNoSuchFile) }
        let open = dir.startAccessingSecurityScopedResource()
        defer { if open { dir.stopAccessingSecurityScopedResource() } }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let to = dir.appendingPathComponent("Pager-\(f.string(from: made)).json")
        try JSONEncoder().encode(self).write(to: to, options: .atomic)
        _ = try JSONDecoder().decode(Backup.self, from: Data(contentsOf: to))
        UserDefaults.standard.set(made, forKey: Self.last)
        let mine = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.range(of: #"^Pager-\d{4}-\d{2}-\d{2}\.json$"#, options: .regularExpression) != nil }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for old in mine.dropLast(Self.keep) { try? FileManager.default.removeItem(at: old) }
    }

    static func read(_ u: URL) throws -> Backup {
        let open = u.startAccessingSecurityScopedResource()
        defer { if open { u.stopAccessingSecurityScopedResource() } }
        return try JSONDecoder().decode(Backup.self, from: Data(contentsOf: u))
    }
}

struct BackupSection: View {
    @EnvironmentObject var l: Listener
    @State private var picking = false
    @State private var restoring = false
    @State private var found: Backup?

    var body: some View {
        Section {
            LabeledContent("Kopia", value: l.backupState)
            Button(Backup.folder == nil ? "Wybierz folder na kopie" : "Zmień folder") { picking = true }
                .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in if case .success(let u) = r { l.backupTo(u) } }
            if Backup.folder != nil { Button("Zrób kopię teraz") { l.backup(force: true) } }
            Button("Przywróć z kopii") { restoring = true }
                .fileImporter(isPresented: $restoring, allowedContentTypes: [.json]) { r in
                    if case .success(let u) = r { found = try? Backup.read(u); if found == nil { l.backupState = "to nie jest kopia Pagera" } }
                }
        } header: { Text("Kopia zapasowa") } footer: {
            Text("Raz dziennie, gdy otworzysz Pagera: serie, Lista, Tablica i przypomnienia. Zostaje 14 ostatnich plików.")
        }
        .confirmationDialog("Zastąpić obecne dane kopią?", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), titleVisibility: .visible) {
            Button("Zastąp danymi z kopii", role: .destructive) { if let f = found { l.restore(f) }; found = nil }
        } message: { Text(found.map { "Kopia z \($0.made.formatted(date: .abbreviated, time: .shortened)): serii \($0.sets.count), na Liście \($0.lista?.items.count ?? 0)." } ?? "") }
    }
}
