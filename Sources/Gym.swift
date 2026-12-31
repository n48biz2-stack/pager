import Foundation

/// Trening w widgecie. Aplikacja zapisuje tylko Gym, widget tylko GymInbox, więc nigdy nie nadpisują sobie nawzajem zmian.
struct Num: Codable, Equatable { var kg: Double, reps: Int }

struct Gym: Codable, Equatable {
    struct Day: Codable, Equatable { var day: String, best: Num, last: Num, count: Int }
    struct Row: Codable, Equatable, Identifiable {
        var id: String, name: String, sets = 3, lo = 6, hi = 10, body = false
        var start: Double?, startReps: Int?
        var days: [Day] = []        // najwyżej 4 ostatnie
    }
    struct Info: Codable, Equatable { var name = "", rir = "", rest = "", tempo = "", warm = false, note = "", how = "" }
    struct Spec: Codable {
        var plan: [String: [Int]] = [:], start: [String: [Double?]] = [:], info: [String: Info] = [:]
        init(plan: [String: [Int]] = [:], start: [String: [Double?]] = [:], info: [String: Info] = [:]) { self.plan = plan; self.start = start; self.info = info }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            plan = try c.decodeIfPresent([String: [Int]].self, forKey: .plan) ?? [:]
            start = try c.decodeIfPresent([String: [Double?]].self, forKey: .start) ?? [:]
            info = try c.decodeIfPresent([String: Info].self, forKey: .info) ?? [:]
        }
    }
    var rows: [Row] = []
    var last = "ua"                 // ostatnio ćwiczony trening
    var lastDay = ""
    var taken: [String] = []        // serie z widgetu, które aplikacja już ma
    static let step = 2.5
    static let titles = ["ua": "Upper A", "la": "Lower A", "ub": "Upper B", "lb": "Lower B"], order = ["ua", "la", "ub", "lb"]

    static func show(_ kg: Double) -> String { let s = String(format: "%.2f", kg); return s.replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression).replacingOccurrences(of: ".", with: ",") }
    static func power(_ n: Num) -> Double { n.kg > 0 ? n.kg * (1 + Double(n.reps) / 30) * 100 : Double(n.reps) }

    mutating func add(_ id: String, _ n: Num, _ day: String) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        if let k = rows[i].days.firstIndex(where: { $0.day == day }) {
            rows[i].days[k].count += 1
            rows[i].days[k].last = n
            if Self.power(n) > Self.power(rows[i].days[k].best) { rows[i].days[k].best = n }
        } else {
            rows[i].days.append(Day(day: day, best: n, last: n, count: 1))
            rows[i].days = Array(rows[i].days.sorted { $0.day < $1.day }.suffix(4))
        }
        if day >= lastDay { lastDay = day; last = String(id.prefix(2)) }
    }

    /// Co wpisać dziś: powyżej zakresu ciężar w górę, w zakresie powtórzenie więcej, dwa razy poniżej ciężar w dół, po 3 tygodniach lżej.
    static func goal(_ r: Row, _ today: String) -> Num { advice(r, today).0 }

    /// Sugestia i krótki powód.
    static func advice(_ r: Row, _ today: String) -> (Num, String) {
        let h = r.days.filter { $0.day < today }, mid = Int((Double(r.lo + r.hi) / 2).rounded())
        guard let d = h.last else { return (Num(kg: r.start ?? (r.body ? 0 : 20), reps: r.startReps.map { $0 + 1 } ?? r.lo), r.startReps != nil ? "Dołóż powtórzenie" : r.start != nil ? "Zapisz, ile powtórzeń wyszło" : r.body ? "Bez ciężaru" : "Sprawdź ciężar") }
        let e = d.best, max1 = e.kg * (1 + Double(e.reps) / 30)
        func down(_ kg: Double) -> Double { max(0, (kg / step + 1e-6).rounded(.down) * step) }
        let fit = down(max1 / (1 + Double(mid) / 30))
        if e.kg > 0, gap(d.day, today) >= 21 { return (Num(kg: down(e.kg * 0.9), reps: mid), "Po przerwie lżej") }
        if e.reps > r.hi {
            if r.body { return (Num(kg: e.kg + step, reps: r.lo), "Dołóż ciężar") }
            let kg = max(e.kg + step, min(fit, down(e.kg * 1.1)))
            return (Num(kg: kg, reps: min(mid, max(r.lo, Int(30 * (max1 / kg - 1) + 1e-6)))), "Dołóż ciężar")
        }
        if e.kg > 0, e.reps < r.lo, h.count > 1, h[h.count - 2].best.reps < r.lo, h[h.count - 2].best.kg <= e.kg { return (Num(kg: min(fit, max(0, e.kg - step)), reps: mid), "Zejdź z ciężaru") }
        return (Num(kg: e.kg, reps: e.reps + 1), "Dołóż powtórzenie")
    }

    static func gap(_ a: String, _ b: String) -> Int {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        guard let x = f.date(from: a), let y = f.date(from: b) else { return 0 }
        return Int((y.timeIntervalSince(x) / 86400).rounded())
    }
}

struct GymInbox: Codable, Equatable {
    struct Put: Codable, Equatable { var key: String, id: String, num: Num, at: Date }
    var puts: [Put] = []
    var day = "", workout: String?, pick: String?, draft: Num?   // wybór ważny tylko danego dnia
    var list: Bool?   // zamiast ćwiczenia cała lista

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        puts = try c.decodeIfPresent([Put].self, forKey: .puts) ?? []
        day = try c.decodeIfPresent(String.self, forKey: .day) ?? ""
        workout = try c.decodeIfPresent(String.self, forKey: .workout)
        pick = try c.decodeIfPresent(String.self, forKey: .pick)
        draft = try c.decodeIfPresent(Num.self, forKey: .draft)
        list = try c.decodeIfPresent(Bool.self, forKey: .list)
    }

    /// Klucze odebranych serii: wszystkie, które widget nadal trzyma, i sto ostatnich. Ucięcie tych pierwszych dublowało serie.
    func received(_ taken: [String]) -> [String] {
        let held = Set(puts.map(\.key))
        return taken.filter { held.contains($0) } + taken.filter { !held.contains($0) }.suffix(100)
    }
}

extension Gym {
    /// „Zaczynam trening" włącza zapisywanie serii stuknięciem w opaskę, „koniec treningu" wyłącza.
    static func mode(_ w: [String]) -> Bool? {
        guard w.count <= 6, w.contains(where: { $0.hasPrefix("trening") }), !w.contains(where: { ["kiedy", "ile", "co", "jaki", "czy", "jak", "nie"].contains($0) }) else { return nil }
        if w.contains(where: { $0.hasPrefix("koniec") || $0.hasPrefix("koncz") || $0.hasPrefix("skoncz") || $0.hasPrefix("zakoncz") }) { return false }
        return w.contains { $0.hasPrefix("zaczyn") || $0.hasPrefix("start") || $0.hasPrefix("rozpocz") } ? true : nil
    }
}

/// To, co widać: stan z aplikacji i świeże wpisy z widgetu razem.
struct GymNow {
    var gym: Gym, box: GymInbox
    let today: String

    init(_ gym: Gym, _ box: GymInbox, _ now: Date, _ calendar: Calendar = .current) {
        self.gym = gym
        self.box = box
        today = Board.day(now, calendar)
        if self.box.day != today { self.box.day = today; self.box.workout = nil; self.box.pick = nil; self.box.draft = nil }
        for p in box.puts where !gym.taken.contains(p.key) { self.gym.add(p.id, p.num, Board.day(p.at, calendar)) }
    }

    var workout: String {
        if let w = box.workout { return w }
        if gym.lastDay == today { return gym.last }
        return Gym.order[((Gym.order.firstIndex(of: gym.last) ?? 0) + 1) % 4]
    }
    var list: [Gym.Row] { gym.rows.filter { $0.id.hasPrefix(workout) } }
    func done(_ r: Gym.Row) -> Gym.Day? { r.days.last.flatMap { $0.day == today ? $0 : nil } }
    func before(_ r: Gym.Row) -> Gym.Day? { r.days.last { $0.day < today } }
    func was(_ r: Gym.Row) -> Num? { before(r)?.best }
    var row: Gym.Row? { list.first { $0.id == box.pick } ?? list.first { (done($0)?.count ?? 0) < $0.sets } ?? list.last }
    var value: Num { box.draft ?? row.map { done($0)?.last ?? Gym.goal($0, today) } ?? Num(kg: 0, reps: 1) }
    /// Czy jest jeszcze co zapisać, gdy nikt nie wybrał ćwiczenia ręcznie.
    var finished: Bool { row.map { box.pick != $0.id && (done($0)?.count ?? 0) >= $0.sets } ?? true }
    var ready: Int { list.filter { done($0) != nil }.count }

    // MARK: Przyciski

    mutating func act(_ kind: String, _ id: String, _ by: Double, _ now: Date, key: String) {
        switch kind {
        case "pick": box.pick = id; box.draft = nil; box.list = false
        case "list": box.list = !(box.list ?? false)
        case "step":
            guard let r = row, let i = list.firstIndex(where: { $0.id == r.id }) else { return }
            box.pick = list[(i + Int(by) + list.count) % list.count].id; box.draft = nil
        case "workout":
            box.workout = Gym.order[((Gym.order.firstIndex(of: workout) ?? 0) + 1) % 4]; box.pick = nil; box.draft = nil
        case "kg": hold(); let v = value; box.draft = Num(kg: min(500, max(0, v.kg + by)), reps: v.reps)
        case "reps": hold(); let v = value; box.draft = Num(kg: v.kg, reps: min(50, max(1, v.reps + Int(by))))
        case "save":
            guard let r = row else { return }
            let v = value, w = workout
            box.puts = box.puts.filter { !gym.taken.contains($0.key) } + [.init(key: key, id: r.id, num: v, at: now)]
            gym.add(r.id, v, today)
            box.workout = w; box.draft = nil
            box.pick = (done(list.first { $0.id == r.id }!)?.count ?? 0) < r.sets ? r.id : nil   // po ostatniej serii następne ćwiczenie
        default: break
        }
    }
    private mutating func hold() { if let r = row { box.pick = r.id } }
}
