import Foundation

/// Tablica dnia: lista rzeczy i odhaczenia. Same nazwy nie są w kodzie, telefon dostaje je w pliku tablica.json.
struct Board: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: String, name: String, icon: String, hour: Int
        var words: [[String]]   // każda grupa to początki słów, które muszą paść razem
    }
    var items: [Item] = []
    var log: [String: [String]] = [:]   // dzień -> odhaczone
    var at = Date.distantPast           // ostatnia zmiana, wygrywa nowsza

    init(items: [Item] = [], log: [String: [String]] = [:], at: Date = .distantPast) { self.items = items; self.log = log; self.at = at }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        items = try c.decode([Item].self, forKey: .items)
        log = try c.decodeIfPresent([String: [String]].self, forKey: .log) ?? [:]
        at = try c.decodeIfPresent(Date.self, forKey: .at) ?? .distantPast
    }

    static let turn = 4   // dzień zmienia się o 4:00, żeby wieczorne dało się odhaczyć po północy

    static func day(_ date: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date.addingTimeInterval(-Double(turn) * 3600))
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func hour(_ date: Date, _ calendar: Calendar = .current) -> Double {
        let h = Double(calendar.component(.hour, from: date)) + Double(calendar.component(.minute, from: date)) / 60
        return h < Double(turn) ? h + 24 : h
    }

    func done(_ now: Date, _ calendar: Calendar = .current) -> [String] {
        let ids = log[Self.day(now, calendar)] ?? []
        return items.map(\.id).filter(ids.contains)
    }

    mutating func mark(_ ids: [String], _ on: Bool, _ now: Date, _ calendar: Calendar = .current) {
        let day = Self.day(now, calendar)
        var set = (log[day] ?? []).filter { !ids.contains($0) }
        if on { set += ids }
        log[day] = set
        for old in log.keys.sorted().dropLast(60) { log[old] = nil }
        at = now
    }

    func streak(_ id: String, _ now: Date, _ calendar: Calendar = .current) -> Int {
        var n = 0, d = now
        if !done(d, calendar).contains(id) { d = calendar.date(byAdding: .day, value: -1, to: d)! }
        while n < 60, done(d, calendar).contains(id) { n += 1; d = calendar.date(byAdding: .day, value: -1, to: d)! }
        return n
    }

    /// Pierwsza nieodhaczona rzecz, której pora już minęła, a bez takiej następna w kolejce.
    func next(_ now: Date, _ calendar: Calendar = .current) -> (item: Item, due: Bool)? {
        let done = done(now, calendar), h = Self.hour(now, calendar), open = items.filter { !done.contains($0.id) }
        guard let i = open.first(where: { h >= Double($0.hour) }) ?? open.first else { return nil }
        return (i, h >= Double(i.hour))
    }

    /// Najbliższe codzienne przypomnienia o tym, co jeszcze niezrobione. Rzeczy z tej samej godziny idą razem.
    func daily(_ now: Date, days: Int, _ calendar: Calendar = .current, wanted: (Item) -> Bool) -> [(at: Date, names: [String])] {
        var out: [Date: [String]] = [:]
        for k in 0..<days {
            let day = calendar.date(byAdding: .day, value: k, to: calendar.startOfDay(for: now))!
            for i in items where wanted(i) {
                let at = calendar.date(bySettingHour: i.hour, minute: 0, second: 0, of: day)!
                if at > now, !(log[Self.day(at, calendar)] ?? []).contains(i.id) { out[at, default: []].append(i.name) }
            }
        }
        return out.keys.sorted().map { ($0, out[$0]!) }
    }

    /// Ile z listy było zrobione w kolejnych dniach, najstarszy pierwszy. Dzień z przeniesionej historii liczy się, nawet gdy nie wiadomo, co to było.
    func past(_ n: Int, _ now: Date, _ calendar: Calendar = .current) -> [Double] {
        (0..<n).reversed().map { k in
            let d = calendar.date(byAdding: .day, value: -k, to: now)!, c = k == 0 ? done(d, calendar).count : (log[Self.day(d, calendar)] ?? []).count
            return items.isEmpty ? 0 : min(1, Double(c) / Double(items.count))
        }
    }

    /// Dopisuje starą historię tylko tam, gdzie nic jeszcze nie ma, i nigdy do dzisiaj.
    mutating func merge(_ old: [String: [String]], _ now: Date, _ calendar: Calendar = .current) -> Bool {
        var changed = false
        for (d, ids) in old where d < Self.day(now, calendar) && log[d] == nil { log[d] = ids; changed = true }
        if changed { at = now }
        return changed
    }

    // MARK: Głos

    enum Said: Equatable { case mark([String], Bool), asked(String), left }

    /// „suplementy zrobione", „cofnij książkę", „co mi zostało". Nic pewnego nie znaczy nil.
    func said(_ words: [String], _ now: Date, _ calendar: Calendar = .current) -> Said? {
        guard !items.isEmpty else { return nil }
        func has(_ stems: [String]) -> Bool { words.contains { w in stems.contains { w.hasPrefix($0) } } }
        let (yes, no) = Done.said(words), off = no || has(["cofn", "odznacz"])
        if !yes, !off { return has(["zosta"]) && has(["co", "ile"]) ? .left : nil }
        let on = yes, asks = words.first == "czy"
        if words.contains("wszystko"), on, !off {
            let h = Self.hour(now, calendar), done = done(now, calendar), due = items.filter { h >= Double($0.hour) && !done.contains($0.id) }
            return due.isEmpty ? nil : .mark(due.map(\.id), true)
        }
        // Najdłuższa pasująca grupa słów wygrywa, a przy remisie rzecz najbliższa tej godzinie.
        let scored = items.compactMap { i -> (Item, Int)? in
            let best = i.words.filter { g in g.allSatisfy { s in words.contains { $0.hasPrefix(s) } } }.map(\.count).max()
            return best.map { (i, $0) }
        }
        guard let top = scored.map(\.1).max() else { return nil }
        let h = Self.hour(now, calendar)
        let pick = scored.filter { $0.1 == top }.map(\.0).min { abs(Double($0.hour) - h) < abs(Double($1.hour) - h) }!
        // „książka i suplementy zrobione": druga rzecz, która nie dzieli słów z pierwszą.
        if asks { return .asked(pick.id) }
        let others = scored.map(\.0).filter { o in o.id != pick.id && !o.words.contains { g in pick.words.contains(g) } }
        return .mark([pick.id] + others.map(\.id), !off)
    }

    /// „Trzy z czterech." W dopełniaczu, bo sama liczba brzmiałaby nieporadnie.
    static func count(_ n: Int, _ all: Int) -> String {
        let a = ["Zero", "Jedna", "Dwie", "Trzy", "Cztery", "Pięć", "Sześć", "Siedem", "Osiem"], b = ["zera", "jednej", "dwóch", "trzech", "czterech", "pięciu", "sześciu", "siedmiu", "ośmiu"]
        return a.indices.contains(n) && b.indices.contains(all) ? "\(a[n]) z \(b[all])." : "\(n) z \(all)."
    }

    func answer(_ s: Said, _ now: Date, _ calendar: Calendar = .current) -> String {
        let done = done(now, calendar), names = { (ids: [String]) in items.filter { ids.contains($0.id) }.map { $0.name.lowercased() }.joined(separator: " i ") }
        switch s {
        case .mark(let ids, let on):
            return (on ? "Jest, " : "Cofnięte, ") + names(ids) + ". " + (done.count == items.count ? "Komplet." : Self.count(done.count, items.count))
        case .asked(let id): return done.contains(id) ? "Tak, zrobione." : "Jeszcze nie."
        case .left:
            let left = items.map(\.id).filter { !done.contains($0) }
            return left.isEmpty ? "Nic, komplet." : "Zostało: " + items.filter { left.contains($0.id) }.map { $0.name.lowercased() }.joined(separator: ", ") + "."
        }
    }
}
