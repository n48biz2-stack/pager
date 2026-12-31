import AppIntents
import SwiftUI
import WidgetKit

struct Tick: AppIntent {
    static var title: LocalizedStringResource = "Odhacz"
    static var isDiscoverable = false
    @Parameter(title: "Rzecz") var id: String
    @Parameter(title: "Zrobione") var on: Bool
    init() {}
    init(id: String, on: Bool) { self.id = id; self.on = on }

    func perform() async throws -> some IntentResult {
        if var b = BoardStore.load().board { b.mark([id], on, Date()); BoardStore.save(b) }
        return .result()
    }
}

struct Entry: TimelineEntry { let date: Date; let state: BoardStore.State }

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), state: .init(board: nil, folder: true, keys: true)) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: Date(), state: BoardStore.load())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let s = BoardStore.load(), now = Date(), c = Calendar.current
        let hours = Set([Board.turn] + (s.board?.items.map(\.hour) ?? []))
        let later = hours.compactMap { c.nextDate(after: now, matching: DateComponents(hour: $0, minute: 0, second: 1), matchingPolicy: .nextTime) }.sorted()
        completion(Timeline(entries: ([now] + later).map { Entry(date: $0, state: s) }, policy: .atEnd))
    }
}

struct BoardEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        let b = entry.state.board ?? Board()
        Group {
            if family == .accessoryRectangular {
                VStack(alignment: .leading, spacing: 3) {
                    Text(b.items.isEmpty ? "Tablica" : b.next(entry.date)?.item.name ?? "Komplet").font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    Text("\(b.done(entry.date).count) z \(b.items.count) dziś").font(.system(size: 15))
                    ProgressView(value: Double(b.done(entry.date).count), total: Double(max(1, b.items.count)))
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                BoardView(board: b, now: entry.date, size: family == .systemLarge ? .large : .medium,
                          trouble: entry.state.board != nil ? nil : "Otwórz Pagera. Stan: " + entry.state.text) { i, on, label in
                    Button(intent: Tick(id: i.id, on: on)) { label }.buttonStyle(.plain)
                }
            }
        }
        .containerBackground(for: .widget) { BoardView<EmptyView>.ground }
    }
}

struct BoardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tablica", provider: Provider()) { BoardEntryView(entry: $0) }
            .configurationDisplayName("Tablica dnia")
            .description("Odhaczasz dotknięciem albo głosem.")
            .supportedFamilies([.systemMedium, .systemLarge, .accessoryRectangular])
    }
}

// MARK: Trening

struct GymAct: AppIntent {
    static var title: LocalizedStringResource = "Trening"
    static var isDiscoverable = false
    @Parameter(title: "Co") var kind: String
    @Parameter(title: "Ćwiczenie") var id: String
    @Parameter(title: "Ile") var by: Double
    init() {}
    init(_ t: GymTap) { kind = t.kind; id = t.id; by = t.by }

    func perform() async throws -> some IntentResult {
        guard let g = Vault.read("trening", Gym.self) else { return .result() }
        var n = GymNow(g, Vault.read("trening-widget", GymInbox.self) ?? GymInbox(), Date())
        n.act(kind, id, by, Date(), key: UUID().uuidString)
        Vault.write("trening-widget", n.box)
        return .result()
    }
}

struct GymEntry: TimelineEntry { let date: Date; let now: GymNow; let info: [String: Gym.Info] }

struct GymProvider: TimelineProvider {
    private func entry(_ d: Date) -> GymEntry {
        GymEntry(date: d, now: GymNow(Vault.read("trening", Gym.self) ?? Gym(), Vault.read("trening-widget", GymInbox.self) ?? GymInbox(), d), info: Vault.read("trening-opis", [String: Gym.Info].self) ?? [:])
    }
    func placeholder(in context: Context) -> GymEntry { GymEntry(date: Date(), now: GymNow(Gym(), GymInbox(), Date()), info: [:]) }
    func getSnapshot(in context: Context, completion: @escaping (GymEntry) -> Void) { completion(entry(Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GymEntry>) -> Void) {
        let next = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: Board.turn, minute: 0, second: 1), matchingPolicy: .nextTime)!
        completion(Timeline(entries: [entry(Date()), entry(next)], policy: .atEnd))
    }
}

/// Największy rozmiar pojawił się w iOS 27, a narzędzia do budowania są starsze, więc szukam go po nazwie dopiero w telefonie.
let tall: [WidgetFamily] = (3...12).compactMap { WidgetFamily(rawValue: $0) }.filter { String(describing: $0).lowercased().contains("portrait") }

struct GymEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GymEntry
    var body: some View {
        GymView(g: entry.now, size: family == .systemMedium ? .medium : tall.contains(family) ? .tall : .large, info: entry.info, photo: picture) { t, label in
            Button(intent: GymAct(t)) { label }.buttonStyle(.plain)
        }.containerBackground(for: .widget) { BoardView<EmptyView>.ground }
    }

    private func picture(_ id: String, _ end: Bool) -> AnyView? {
        guard let p = Bundle.main.path(forResource: "\(id)_\(end ? 1 : 0)", ofType: "jpg", inDirectory: "Zdjecia"), let i = UIImage(contentsOfFile: p) else { return nil }
        let v = Image(uiImage: i).resizable()
        // Przezroczysty ekran zamieniłby zdjęcie w białą plamę.
        if #available(iOS 18.0, *) { return AnyView(v.widgetAccentedRenderingMode(.fullColor).scaledToFill()) }
        return AnyView(v.scaledToFill())
    }
}

struct GymWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "trening", provider: GymProvider()) { GymEntryView(entry: $0) }
            .configurationDisplayName("Trening")
            .description("Serie zapisujesz głosem albo tutaj.")
            .supportedFamilies([.systemMedium, .systemLarge] + tall)
    }
}

// MARK: Lista

struct ListaAct: AppIntent {
    static var title: LocalizedStringResource = "Lista"
    static var isDiscoverable = false
    @Parameter(title: "Co") var kind: String
    @Parameter(title: "Rzecz") var id: String
    init() {}
    init(_ kind: String, _ id: String) { self.kind = kind; self.id = id }

    func perform() async throws -> some IntentResult {
        guard var l = Vault.read("lista", Lista.self) else { return .result() }
        if kind == "page" { l.page += 1 } else { l.toggle(id, Date()) }
        Vault.write("lista", l)
        return .result()
    }
}

struct ListaEntry: TimelineEntry { let date: Date; let l: Lista }

struct ListaProvider: TimelineProvider {
    private var now: Lista { Vault.read("lista", Lista.self) ?? Lista() }
    func placeholder(in context: Context) -> ListaEntry { ListaEntry(date: Date(), l: Lista()) }
    func getSnapshot(in context: Context, completion: @escaping (ListaEntry) -> Void) { completion(ListaEntry(date: Date(), l: now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ListaEntry>) -> Void) {
        let l = now, d = Date(), night = Calendar.current.startOfDay(for: d.addingTimeInterval(86400)).addingTimeInterval(1)
        let fade = l.items.compactMap(\.done).map { $0.addingTimeInterval(61) }.filter { $0 > d }
        completion(Timeline(entries: ([d] + fade + [night]).sorted().map { ListaEntry(date: $0, l: l) }, policy: .atEnd))
    }
}

struct ListaEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ListaEntry
    var body: some View {
        ListaView(l: entry.l, now: entry.date, large: family == .systemLarge) { kind, id, label in Button(intent: ListaAct(kind, id)) { label }.buttonStyle(.plain) }
            .containerBackground(for: .widget) { BoardView<EmptyView>.ground }
    }
}

struct ListaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "lista", provider: ListaProvider()) { ListaEntryView(entry: $0) }
            .configurationDisplayName("Lista")
            .description("Rzeczy do zrobienia i terminy. Dodajesz głosem.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}

@main
struct PagerWidgets: WidgetBundle {
    var body: some Widget { BoardWidget(); GymWidget(); ListaWidget() }
}
