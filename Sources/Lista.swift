import Foundation

/// Jedna lista: rzeczy do zrobienia i terminy. Treść jest tylko w telefonie.
struct Lista: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: String, text: String
        var date: Date?, timed = false      // termin, z godziną albo na cały dzień
        var added = Date(), done: Date?
        var remind: Date?, pulses: Int?     // własna pora przypomnienia i liczba wibracji
        var quick = false                   // „za 20 minut": po dniu nikogo już nie obchodzi

        init(id: String, text: String, date: Date? = nil, timed: Bool = false, added: Date = Date(), done: Date? = nil, remind: Date? = nil, pulses: Int? = nil, quick: Bool = false) {
            self.id = id; self.text = text; self.date = date; self.timed = timed; self.added = added; self.done = done; self.remind = remind; self.pulses = pulses; self.quick = quick
        }
        // Brak nowego pola w starym zapisie nie może kasować listy.
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            text = try c.decode(String.self, forKey: .text)
            date = try c.decodeIfPresent(Date.self, forKey: .date)
            timed = try c.decodeIfPresent(Bool.self, forKey: .timed) ?? false
            added = try c.decodeIfPresent(Date.self, forKey: .added) ?? Date()
            done = try c.decodeIfPresent(Date.self, forKey: .done)
            remind = try c.decodeIfPresent(Date.self, forKey: .remind)
            pulses = try c.decodeIfPresent(Int.self, forKey: .pulses)
            quick = try c.decodeIfPresent(Bool.self, forKey: .quick) ?? false
        }
    }
    struct Dropped: Codable, Equatable { var item: Item, at: Date }
    var items: [Item] = []
    var gone: [String] = []                 // usunięte, żeby plik z komputera ich nie przywrócił
    var page = 0
    var trash: [Dropped] = []               // kosz na 7 dni

    init(items: [Item] = []) { self.items = items }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        items = try c.decode([Item].self, forKey: .items)
        gone = try c.decodeIfPresent([String].self, forKey: .gone) ?? []
        page = try c.decodeIfPresent(Int.self, forKey: .page) ?? 0
        trash = try c.decodeIfPresent([Dropped].self, forKey: .trash) ?? []
    }

    /// Terminy sprzed dzisiaj, które nadal nie są zrobione. Nie znikają, dopóki ktoś ich nie odhaczy albo nie usunie.
    func overdue(_ now: Date, _ c: Calendar = .current) -> [Item] {
        items.filter { $0.done == nil && !$0.quick && ($0.date.map { $0 < c.startOfDay(for: now) } ?? false) }.sorted { $0.date! < $1.date! }
    }

    /// Rzeczy bez terminu, nowe na górze. Odhaczone znikają po minucie, żeby dało się cofnąć.
    func tasks(_ now: Date, _ c: Calendar = .current) -> [Item] {
        let fresh = { (i: Item) in i.done.map { now.timeIntervalSince($0) < 60 } ?? true }
        let late = items.filter { i in !i.quick && fresh(i) && (i.date.map { $0 < c.startOfDay(for: now) } ?? false) }.sorted { $0.date! < $1.date! }
        return late + items.filter { $0.date == nil && fresh($0) }.sorted { $0.added > $1.added }
    }
    func open(_ now: Date = Date(), _ c: Calendar = .current) -> [Item] { overdue(now, c) + items.filter { $0.date == nil && $0.done == nil }.sorted { $0.added > $1.added } }
    /// Terminy od najbliższego. Miniony przechodzi następnego dnia do zaległych.
    func dates(_ now: Date, _ c: Calendar = .current) -> [Item] {
        items.filter { $0.done == nil && ($0.date.map { $0 >= c.startOfDay(for: now) } ?? false) }.sorted { $0.date! < $1.date! }
    }
    func pages(_ now: Date, _ size: Int) -> Int { max(1, (tasks(now).count + size - 1) / size) }

    mutating func toggle(_ id: String, _ now: Date) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].done = items[i].done == nil ? now : nil } }
    mutating func remove(_ id: String, _ now: Date = Date()) {
        if let i = items.first(where: { $0.id == id }) { trash.append(Dropped(item: i, at: now)) }
        items.removeAll { $0.id == id }
        gone = Array((gone + [id]).suffix(200))
    }
    mutating func restore(_ id: String) {
        guard let k = trash.lastIndex(where: { $0.item.id == id }) else { return }
        items.append(trash.remove(at: k).item)
        gone.removeAll { $0 == id }
    }
    mutating func merge(_ new: [Item]) -> [Item] {
        let add = new.filter { n in !gone.contains(n.id) && !items.contains { $0.id == n.id } }
        items += add
        return add
    }
    /// Stare odhaczone i minione błahostki odpadają. Zaległego nie kasuje nigdy.
    mutating func clean(_ now: Date) {
        let old = items.filter { i in (i.done.map { now.timeIntervalSince($0) > 30 * 86400 } ?? false) || (i.quick && now.timeIntervalSince(i.date ?? now) > 2 * 86400) }.map(\.id)
        items.removeAll { old.contains($0.id) }
        if !old.isEmpty { gone = Array((gone + old).suffix(200)) }
        trash.removeAll { now.timeIntervalSince($0.at) > 7 * 86400 }
    }

    // MARK: Głos

    enum Said: Equatable { case add(String, Date?, Bool), done(String), undo(String), restore(String), keep(String), drop(String), which, tasks, dates(Date?) }

    func said(_ text: String, _ now: Date, _ c: Calendar = .current) -> Said? {
        let t = Parser.tokens(text), w = t.map(\.norm)
        guard let first = w.first else { return nil }
        func has(_ stems: [String]) -> Bool { w.contains { x in stems.contains { x.hasPrefix($0) } } }
        if ["zapisz", "dodaj", "dopisz", "zanotuj"].contains(first) {
            var rest = Array(t.dropFirst())
            let skip: Set<String> = ["mi", "prosze", "ze", "zeby", "zebym", "tez", "jeszcze"]
            while let x = rest.first?.norm {
                if skip.contains(x) { rest.removeFirst() }
                else if rest.count > 1, ["na", "do"].contains(x), rest[1].norm.hasPrefix("list") { rest.removeFirst(2) }
                else { break }
            }
            let (date, timed, words) = When.find(rest, now, c)
            let s = words.map(\.raw).joined(separator: " ")
            guard let f = s.first else { return nil }
            return .add(f.uppercased() + s.dropFirst(), date, timed)
        }
        let ask = w.contains { ["co", "jakie", "jaki", "ile", "kiedy", "czy"].contains($0) }
        if ask, has(["lista", "liscie", "zadani", "zadan", "do"]), has(["lista", "liscie", "zadani", "zadan", "zrobieni"]) { return .tasks }
        if ask, has(["termin", "spotka", "plan"]) || (has(["mam"]) && When.find(t, now, c).date != nil) {
            let d = When.find(t, now, c).date
            return .dates(d.map { c.startOfDay(for: $0) })
        }
        let undo = has(["cofn", "odznacz", "przywroc"]), drop = has(["usun", "skresl", "wykresl", "wyrzuc"])
        let (on, not) = Done.said(w)
        guard undo || drop || on || not, !ask else { return nil }
        if undo, w.count <= 2, let l = trash.last, now.timeIntervalSince(l.at) < 600, w.count == 1 || w[1].hasPrefix("usun") { return .restore(l.item.id) }
        // Porównuję początki słów, bo „meldunek" i „meldunku" to to samo.
        let pool = undo ? items.filter { $0.done != nil } + trash.map(\.item) : items.filter { $0.done == nil && (!$0.quick || ($0.date ?? now) >= c.startOfDay(for: now)) }
        func stem(_ s: String) -> String { String(s.prefix(max(4, s.count - 3))) }
        let spoken = w.filter { $0.count > 3 }
        let score = pool.map { i in (i, Parser.tokens(i.text).map(\.norm).filter { x in x.count > 3 && spoken.contains { $0.hasPrefix(stem(x)) || x.hasPrefix(stem($0)) } }.count) }.filter { $0.1 > 0 }
        guard let top = score.map(\.1).max() else { return nil }
        let best = score.filter { $0.1 == top }
        guard best.count == 1 else { return .which }
        let id = best[0].0.id
        if undo { return trash.contains { $0.item.id == id } ? .restore(id) : .undo(id) }
        return drop ? .drop(id) : not ? .keep(id) : .done(id)
    }

    static let monthNames = ["stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca", "sierpnia", "września", "października", "listopada", "grudnia"]
    static let dayNames = ["pierwszego", "drugiego", "trzeciego", "czwartego", "piątego", "szóstego", "siódmego", "ósmego", "dziewiątego", "dziesiątego", "jedenastego", "dwunastego", "trzynastego",
                           "czternastego", "piętnastego", "szesnastego", "siedemnastego", "osiemnastego", "dziewiętnastego", "dwudziestego", "dwudziestego pierwszego", "dwudziestego drugiego",
                           "dwudziestego trzeciego", "dwudziestego czwartego", "dwudziestego piątego", "dwudziestego szóstego", "dwudziestego siódmego", "dwudziestego ósmego", "dwudziestego dziewiątego",
                           "trzydziestego", "trzydziestego pierwszego"]
    static let weekdays = ["w niedzielę", "w poniedziałek", "we wtorek", "w środę", "w czwartek", "w piątek", "w sobotę"]

    // MARK: Odpowiedź

    /// „w poniedziałek o 10:00", dalsze terminy z datą.
    static func say(_ d: Date, _ timed: Bool, _ now: Date, _ c: Calendar = .current) -> String {
        let n = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: d)).day!, p = c.dateComponents([.day, .month, .weekday, .hour, .minute], from: d)
        let day = n == 0 ? "dziś" : n == 1 ? "jutro" : n < 7 ? weekdays[p.weekday! - 1] : dayNames[p.day! - 1] + " " + monthNames[p.month! - 1]
        return day + (timed ? String(format: " o %d:%02d", p.hour!, p.minute!) : "")
    }

    static func count(_ n: Int) -> String {
        let f = ["zero", "jedno", "dwa", "trzy", "cztery", "pięć", "sześć", "siedem", "osiem", "dziewięć", "dziesięć"]
        let w = n == 1 ? "zadanie" : (2...4).contains(n % 10) && !(12...14).contains(n % 100) ? "zadania" : "zadań"
        return (f.indices.contains(n) ? f[n] : "\(n)") + " " + w
    }

    func answer(_ s: Said, _ now: Date, _ c: Calendar = .current) -> String {
        func name(_ id: String) -> String { (items + trash.map(\.item)).last { $0.id == id }?.text ?? "" }
        switch s {
        case .add(let t, let d, let timed): return "Zapisane. " + t + (d.map { ", " + Self.say($0, timed, now, c) } ?? "") + "."
        case .done(let id): return "Zrobione, " + name(id) + "."
        case .keep(let id): return "Okej, zostaje na liście, " + name(id) + "."
        case .undo(let id), .restore(let id): return "Wraca na listę, " + name(id) + "."
        case .drop(let id): return "Usunięte, " + name(id) + "."
        case .which: return "Pasuje więcej niż jedna rzecz. Powiedz dokładniej."
        case .tasks:
            let late = overdue(now, c), o = open(now, c).filter { i in !late.contains { $0.id == i.id } }
            let first = late.isEmpty ? "" : "Zaległe: " + late.prefix(3).map(\.text).joined(separator: ", ") + ". "
            if o.isEmpty { return first.isEmpty ? "Lista jest pusta." : first.trimmingCharacters(in: .whitespaces) }
            return first + "Masz " + Self.count(o.count) + ". " + o.prefix(5).map(\.text).joined(separator: ", ") + (o.count > 5 ? " i jeszcze \(o.count - 5)" : "") + "."
        case .dates(let day):
            let all = dates(now, c).filter { i in day.map { c.isDate(i.date!, inSameDayAs: $0) } ?? true }
            if all.isEmpty { return day == nil ? "Nie masz żadnych terminów." : "Nic nie masz zapisane." }
            return all.prefix(3).map { $0.text + ", " + Self.say($0.date!, $0.timed, now, c) }.joined(separator: ". ") + "."
        }
    }
}

/// Czy ktoś mówi, że coś jest już zrobione. Plany („zrobię", „muszę zrobić") się nie liczą, a „nie zrobiłem" znaczy odwrotnie.
enum Done {
    private static let words = ["zrobil", "zrobion", "odhacz", "zaznacz", "zalatwil", "zalatwion", "gotow", "zalicz", "skonczyl", "skonczon", "kupil", "kupion", "wzial", "wziel", "wziet", "przeczytal", "przeczytan",
                                "polkn", "oddal", "oddan", "odebral", "odebran", "wyslal", "wyslan", "zaplacil", "zaplacon"]
    static func said(_ w: [String]) -> (yes: Bool, no: Bool) {
        guard let i = w.firstIndex(where: { x in words.contains { x.hasPrefix($0) } }) else { return (false, w.contains { $0.hasPrefix("niezrobi") }) }
        // „gotowanie" to nie „gotowe".
        if w[i].hasPrefix("gotowa") && w[i] != "gotowa" { return (false, false) }
        let no = w[..<i].suffix(4).contains("nie")
        return (!no, no)
    }
}
