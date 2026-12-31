import Foundation

/// Jedna lista: rzeczy do zrobienia i terminy. Treść jest tylko w telefonie.
struct Lista: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: String, text: String
        var date: Date?, timed = false      // termin, z godziną albo na cały dzień
        var added = Date(), done: Date?
    }
    var items: [Item] = []
    var gone: [String] = []                 // usunięte, żeby plik z komputera ich nie przywrócił
    var page = 0

    /// Rzeczy bez terminu, nowe na górze. Odhaczone znikają po minucie, żeby dało się cofnąć.
    func tasks(_ now: Date) -> [Item] { items.filter { $0.date == nil && ($0.done.map { now.timeIntervalSince($0) < 60 } ?? true) }.sorted { $0.added > $1.added } }
    func open() -> [Item] { items.filter { $0.date == nil && $0.done == nil }.sorted { $0.added > $1.added } }
    /// Terminy od najbliższego. Miniony znika następnego dnia.
    func dates(_ now: Date, _ c: Calendar = .current) -> [Item] {
        items.filter { $0.done == nil && ($0.date.map { $0 >= c.startOfDay(for: now) } ?? false) }.sorted { $0.date! < $1.date! }
    }
    func pages(_ now: Date, _ size: Int) -> Int { max(1, (tasks(now).count + size - 1) / size) }

    mutating func toggle(_ id: String, _ now: Date) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].done = items[i].done == nil ? now : nil } }
    mutating func remove(_ id: String) { items.removeAll { $0.id == id }; gone = Array((gone + [id]).suffix(200)) }
    mutating func merge(_ new: [Item]) -> [Item] {
        let add = new.filter { n in !gone.contains(n.id) && !items.contains { $0.id == n.id } }
        items += add
        return add
    }
    mutating func clean(_ now: Date) {   // stare odhaczone i dawno minione terminy
        for i in items where (i.done.map { now.timeIntervalSince($0) > 30 * 86400 } ?? false) || (i.date.map { now.timeIntervalSince($0) > 30 * 86400 } ?? false) { remove(i.id) }
    }

    // MARK: Głos

    enum Said: Equatable { case add(String, Date?, Bool), done(String), undo(String), drop(String), which, tasks, dates(Date?) }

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
            let (date, timed, words) = Self.when(rest, now, c)
            let s = words.map(\.raw).joined(separator: " ")
            guard let f = s.first else { return nil }
            return .add(f.uppercased() + s.dropFirst(), date, timed)
        }
        let ask = w.contains { ["co", "jakie", "jaki", "ile", "kiedy", "czy"].contains($0) }
        if ask, has(["lista", "liscie", "zadani", "zadan", "do"]), has(["lista", "liscie", "zadani", "zadan", "zrobieni"]) { return .tasks }
        if ask, has(["termin", "spotka", "plan"]) || (has(["mam"]) && Self.when(t, now, c).0 != nil) {
            let d = Self.when(t, now, c).0
            return .dates(d.map { c.startOfDay(for: $0) })
        }
        let undo = has(["cofn", "odznacz", "przywroc"]), drop = has(["usun", "skresl", "wykresl", "wyrzuc"])
        let on = has(["zrobi", "odhacz", "zalatwi", "gotow", "zalicz", "skoncz", "kupion", "kupil"])
        guard undo || drop || on, !ask else { return nil }
        // Porównuję początki słów, bo „meldunek" i „meldunku" to to samo.
        let pool = undo ? items.filter { $0.done != nil } : items.filter { $0.done == nil && ($0.date.map { $0 >= c.startOfDay(for: now) } ?? true) }
        func stem(_ s: String) -> String { String(s.prefix(max(4, s.count - 3))) }
        let spoken = w.filter { $0.count > 3 }
        let score = pool.map { i in (i, Parser.tokens(i.text).map(\.norm).filter { x in x.count > 3 && spoken.contains { $0.hasPrefix(stem(x)) || x.hasPrefix(stem($0)) } }.count) }.filter { $0.1 > 0 }
        guard let top = score.map(\.1).max() else { return nil }
        let best = score.filter { $0.1 == top }
        guard best.count == 1 else { return .which }
        let id = best[0].0.id
        return undo ? .undo(id) : drop ? .drop(id) : .done(id)
    }

    /// Wyjmuje z wypowiedzi dzień i godzinę: „w poniedziałek o 10", „jutro", „4 stycznia o 13:30", „za tydzień".
    static func when(_ t: [Token], _ now: Date, _ c: Calendar = .current) -> (Date?, Bool, [Token]) {
        var used = Set<Int>(), day: Date?, minutes: Int?
        let today = c.startOfDay(for: now), nums = Parser.numbers(t)
        func plus(_ n: Int) -> Date { c.date(byAdding: .day, value: n, to: today)! }
        func use(_ i: Int) {   // razem ze słowem przed nim: „w", „na", „do"
            used.insert(i)
            var k = i - 1
            while k >= 0, ["w", "we", "na", "do", "dnia", "najblizszy", "najblizsza", "przyszly", "przyszla"].contains(t[k].norm) { used.insert(k); k -= 1 }
        }
        let week = [("niedziel", 1), ("poniedzial", 2), ("wtor", 3), ("srod", 4), ("czwartek", 5), ("czwartku", 5), ("piatek", 6), ("piatku", 6), ("sobot", 7)]
        for i in t.indices where day == nil {
            let x = t[i].norm
            if ["dzis", "dzisiaj"].contains(x) { day = today; use(i) }
            else if x == "jutro" { day = plus(1); use(i) }
            else if x == "pojutrze" { day = plus(2); use(i) }
            else if let (_, n) = week.first(where: { x.hasPrefix($0.0) }) {
                let ahead = (n - c.component(.weekday, from: now) + 7) % 7
                day = plus(ahead == 0 ? 7 : ahead); use(i)
            } else if x == "za", i + 1 < t.count {
                let n = nums.first { $0.start == i + 1 }, at = n?.end ?? i + 1, count = Int(n?.value ?? 1)
                guard at < t.count else { continue }
                let u = t[at].norm
                let step = u.hasPrefix("tydzien") || u.hasPrefix("tygodn") ? 7 : u.hasPrefix("dzien") || u == "dni" ? 1 : 0
                if step > 0 { day = plus(step * count); for k in i...at { used.insert(k) } }
            } else if let m = months.firstIndex(where: { x.hasPrefix($0) }), i > 0 {
                let d = Int(t[i - 1].norm) ?? days[t[i - 1].norm]
                if let d, let y = next(d, m + 1, now, c) { day = y; used.insert(i); use(i - 1) }
            } else if let r = x.range(of: #"^\d{1,2}\.\d{2}$"#, options: .regularExpression), i == 0 || t[i - 1].norm != "o" {
                let p = x[r].split(separator: ".").compactMap { Int($0) }
                if p.count == 2, let y = next(p[0], p[1], now, c) { day = y; use(i) }
            }
        }
        for i in t.indices where t[i].norm == "o" && i + 1 < t.count && !used.contains(i) {
            var k = i + 1
            if t[k].norm.hasPrefix("godzin"), k + 1 < t.count { k += 1 }
            var h: Int?, m = 0, end = k + 1
            let x = t[k].norm
            if x == "dwudziestej" { h = 20; if end < t.count, let e = Parser.ordinals[t[end].norm], e <= 3 { h = 20 + e; end += 1 } }
            else if let o = Parser.ordinals[x] { h = o }
            else if x.contains(".") { let p = x.split(separator: ".").compactMap { Int($0) }; if p.count == 2, p[1] < 60 { h = p[0]; m = p[1] } }
            else if let n = nums.first(where: { $0.start == k }) { h = Int(n.value); end = n.end }
            guard var hour = h, (0...24).contains(hour) else { continue }
            if let n = nums.first(where: { $0.start == end }), (0...59).contains(n.value), n.value >= 10 || t[end].colon { m = Int(n.value); end = n.end }
            for q in i..<end { used.insert(q) }
            let eve = t.firstIndex { $0.norm == "wieczorem" }, noon = t.firstIndex { $0.norm == "poludniu" }, morning = t.firstIndex { $0.norm == "rano" }
            if let eve { used.insert(eve) }
            if let noon { used.insert(noon); if noon > 0, t[noon - 1].norm == "po" { used.insert(noon - 1) } }
            if let morning { used.insert(morning) }
            if hour < 12, eve != nil || noon != nil || (hour < 7 && morning == nil) { hour += 12 }
            minutes = hour * 60 + m
            break
        }
        let rest = t.indices.filter { !used.contains($0) }.map { t[$0] }
        guard let minutes else { return (day, false, rest) }
        var date = c.date(byAdding: .minute, value: minutes, to: day ?? today)!
        if day == nil, date <= now { date = c.date(byAdding: .day, value: 1, to: date)! }
        return (date, true, rest)
    }

    private static func next(_ d: Int, _ m: Int, _ now: Date, _ c: Calendar) -> Date? {
        guard (1...31).contains(d), (1...12).contains(m) else { return nil }
        let y = c.component(.year, from: now)
        for k in 0...1 { if let x = c.date(from: DateComponents(year: y + k, month: m, day: d)), x >= c.startOfDay(for: now) { return x } }
        return nil
    }

    private static let months = ["styczni", "luteg", "marca", "kwietni", "maja", "czerwc", "lipc", "sierpni", "wrzesni", "pazdziernik", "listopad", "grudni"]
    static let monthNames = ["stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca", "sierpnia", "września", "października", "listopada", "grudnia"]
    static let dayNames = ["pierwszego", "drugiego", "trzeciego", "czwartego", "piątego", "szóstego", "siódmego", "ósmego", "dziewiątego", "dziesiątego", "jedenastego", "dwunastego", "trzynastego",
                           "czternastego", "piętnastego", "szesnastego", "siedemnastego", "osiemnastego", "dziewiętnastego", "dwudziestego", "dwudziestego pierwszego", "dwudziestego drugiego",
                           "dwudziestego trzeciego", "dwudziestego czwartego", "dwudziestego piątego", "dwudziestego szóstego", "dwudziestego siódmego", "dwudziestego ósmego", "dwudziestego dziewiątego",
                           "trzydziestego", "trzydziestego pierwszego"]
    private static let days = Dictionary(uniqueKeysWithValues: dayNames.enumerated().filter { !$0.element.contains(" ") }.map { (String(Parser.fold($0.element)), $0.offset + 1) })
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
        func name(_ id: String) -> String { items.first { $0.id == id }?.text ?? "" }
        switch s {
        case .add(let t, let d, let timed): return "Zapisane. " + t + (d.map { ", " + Self.say($0, timed, now, c) } ?? "") + "."
        case .done(let id): return "Zrobione, " + name(id) + "."
        case .undo(let id): return "Wraca na listę, " + name(id) + "."
        case .drop(let id): return "Usunięte, " + name(id) + "."
        case .which: return "Pasuje więcej niż jedna rzecz. Powiedz dokładniej."
        case .tasks:
            let o = open()
            if o.isEmpty { return "Lista jest pusta." }
            return "Masz " + Self.count(o.count) + ". " + o.prefix(5).map(\.text).joined(separator: ", ") + (o.count > 5 ? " i jeszcze \(o.count - 5)" : "") + "."
        case .dates(let day):
            let all = dates(now, c).filter { i in day.map { c.isDate(i.date!, inSameDayAs: $0) } ?? true }
            if all.isEmpty { return day == nil ? "Nie masz żadnych terminów." : "Nic nie masz zapisane." }
            return all.prefix(3).map { $0.text + ", " + Self.say($0.date!, $0.timed, now, c) }.joined(separator: ". ") + "."
        }
    }
}
