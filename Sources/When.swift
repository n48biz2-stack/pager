import Foundation

/// Jedyne miejsce, które rozumie dni i godziny: „jutro o 8 rano", „za 2 dni o 10", „o wpół do ósmej", „w piątek po południu o 3".
/// Gdy nie wiadomo, czy rano, czy wieczorem, wygrywa najbliższa taka godzina w przyszłości.
enum When {
    enum Part { case morning, afternoon, evening, night }

    /// `loose`: samo „wieczorem" też wystarcza jako pora. Tak rozumiemy przypomnienia, a na Liście to zwykłe słowo.
    static func find(_ t: [Token], _ now: Date, _ c: Calendar = .current, loose: Bool = false) -> (date: Date?, timed: Bool, rest: [Token]) {
        let w = t.map(\.norm), nums = Parser.numbers(t), today = c.startOfDay(for: now)
        var used = Set<Int>(), day: Date?, minutes: Int?
        func plus(_ n: Int) -> Date { c.date(byAdding: .day, value: n, to: today)! }
        func use(_ i: Int) {   // razem ze słowem przed nim: „w", „na", „do"
            used.insert(i)
            var k = i - 1
            while k >= 0, ["w", "we", "na", "do", "dnia", "najblizszy", "najblizsza", "przyszly", "przyszla"].contains(w[k]) { used.insert(k); k -= 1 }
        }
        func rest() -> [Token] { t.indices.filter { !used.contains($0) }.map { t[$0] } }

        for i in w.indices where w[i] == "za" && i + 1 < w.count {
            if w[i + 1] == "kwadrans", i + 2 < w.count, let h = nominative[w[i + 2]] { minutes = h * 60 - 15; used.formUnion([i, i + 1, i + 2]); break }
            guard let s = span(t, nums, i + 1) else { continue }
            used.formUnion(i..<s.end)
            if s.seconds > 0 {
                guard s.seconds < 400 * 86400 else { continue }
                return (c.date(byAdding: .day, value: s.days, to: now)!.addingTimeInterval(s.seconds), true, rest())
            }
            day = s.months > 0 ? c.date(byAdding: .month, value: s.months, to: today) : plus(s.days)
            break
        }
        for i in w.indices where day == nil && !used.contains(i) {
            let x = w[i], afterO = i > 0 && isAt(w[i - 1])
            if ["dzis", "dzisiaj"].contains(x) { day = today; use(i) }
            else if x == "jutro" { day = plus(1); use(i) }
            else if x == "pojutrze" { day = plus(2); use(i) }
            else if let (_, n) = week.first(where: { x.hasPrefix($0.0) }) {
                let ahead = (n - c.component(.weekday, from: now) + 7) % 7
                day = plus(ahead == 0 ? 7 : ahead); use(i)
            } else if i > 0, let m = months.firstIndex(where: { x.hasPrefix($0) }) {
                if let d = Int(w[i - 1]) ?? dayWords[w[i - 1]], let y = next(d, m + 1, now, c) { day = y; used.insert(i); use(i - 1) }
            } else if !afterO, x.range(of: #"^\d{1,2}\.\d{2}$"#, options: .regularExpression) != nil {
                let p = x.split(separator: ".").compactMap { Int($0) }
                if p.count == 2, let y = next(p[0], p[1], now, c) { day = y; use(i) }
            }
        }
        for i in w.indices where minutes == nil && !used.contains(i) {
            var hit: (minutes: Int, end: Int)?
            if isAt(w[i]) { hit = clock(t, nums, i + 1) }
            else if w[i] == "wpol" || w[i] == "kwadrans" { hit = clock(t, nums, i) }
            else if w[i] == "w", i + 1 < w.count, w[i + 1].hasPrefix("poludni") { hit = (720, i + 2) }
            if let h = hit { minutes = h.minutes; used.formUnion(i..<h.end) }
        }

        var part: Part?, marks: [Int] = []
        for i in w.indices where part == nil && !used.contains(i) {
            if w[i] == "rano" { part = .morning; marks = [i] }
            else if w[i] == "wieczorem" || (w[i] == "wieczor" && i > 0 && (w[i - 1] == "na" || day != nil)) { part = .evening; marks = [i] }
            else if w[i].hasPrefix("poludni"), i > 0, w[i - 1] == "po" { part = .afternoon; marks = [i - 1, i] }
            else if w[i] == "nocy", i > 0, w[i - 1] == "w" { part = .night; marks = [i - 1, i] }
        }
        if minutes != nil || loose { used.formUnion(marks) } else { part = nil }

        func at(_ d: Date, _ m: Int) -> Date {
            let base = c.date(byAdding: .day, value: m / 1440, to: d)!
            return c.date(bySettingHour: m % 1440 / 60, minute: m % 60, second: 0, of: base)!
        }
        guard var m = minutes else {
            guard loose, let part else { return (day, false, rest()) }
            let usual = [Part.morning: 540, .afternoon: 900, .evening: 1200, .night: 1320][part]!, d = at(day ?? today, usual)
            return (day == nil && d <= now ? at(plus(1), usual) : d, true, rest())
        }
        if m < 720 {
            switch part {
            case .afternoon, .evening: m += 720
            case .night where m >= 540: m += 720
            case .morning, .night: break
            case nil:
                if let day, day != today { if m >= 60, m < 420 { m += 720 } }          // „jutro o 5" to 17
                else {
                    let near = [at(today, m), at(today, m + 720)].first { $0 > now }
                    return (near ?? at(plus(1), m), true, rest())
                }
            }
        }
        let d = at(day ?? today, m)
        return (d <= now && (day == nil || day == today) ? at(plus(1), m) : d, true, rest())
    }

    static func isAt(_ w: String) -> Bool { ["o", "kolo", "okolo"].contains(w) }

    /// Godzina od podanego miejsca: „17", „17:30", „19.45", „siódmej trzydzieści", „wpół do ósmej", „kwadrans po siódmej", „północy".
    static func clock(_ t: [Token], _ nums: [Parser.Num], _ start: Int) -> (minutes: Int, end: Int)? {
        var i = start
        guard i < t.count else { return nil }
        if t[i].norm.hasPrefix("godzin"), i + 1 < t.count { i += 1 }
        let x = t[i].norm
        if x == "wpol", i + 2 < t.count, t[i + 1].norm == "do", let h = hour(t, nums, i + 2) { return ((h.0 * 60 + 1410) % 1440, h.1) }
        if x == "kwadrans", i + 2 < t.count, t[i + 1].norm == "po", let h = hour(t, nums, i + 2) { return (h.0 * 60 + 15, h.1) }
        if x.hasPrefix("poludni") { return (720, i + 1) }
        if x.hasPrefix("polnoc") { return (1440, i + 1) }
        if x.contains(".") {
            let p = x.split(separator: ".").compactMap { Int($0) }
            return p.count == 2 && p[0] < 24 && p[1] < 60 ? (p[0] * 60 + p[1], i + 1) : nil
        }
        guard let (h, end) = hour(t, nums, i) else { return nil }
        // „o 17 30 minut spaceru": trzydzieści to już długość, a nie minuty.
        if let n = nums.first(where: { $0.start == end }), (0...59).contains(n.value), n.value >= 10 || t[end].colon, h < 24, n.end >= t.count || unit(t[n.end].norm) == nil {
            return (h * 60 + Int(n.value), n.end)
        }
        return (h * 60, end)
    }

    private static func hour(_ t: [Token], _ nums: [Parser.Num], _ i: Int) -> (Int, Int)? {
        let x = t[i].norm
        if x == "dwudziestej" {
            if i + 1 < t.count, let e = Parser.ordinals[t[i + 1].norm], e <= 3 { return (20 + e, i + 2) }
            return (20, i + 1)
        }
        if let o = Parser.ordinals[x] { return (o, i + 1) }
        guard let n = nums.first(where: { $0.start == i }), n.value == n.value.rounded(), (0...24).contains(n.value) else { return nil }
        return (Int(n.value), n.end)
    }

    /// Odcinek czasu: „2 dni", „godzinę i 15 minut", „półtorej godziny", „tydzień".
    private static func span(_ t: [Token], _ nums: [Parser.Num], _ start: Int) -> (seconds: Double, days: Int, months: Int, end: Int)? {
        var i = start, seconds = 0.0, days = 0, months = 0, end = start
        while i < t.count {
            var n = 1.0, k = i
            let w = t[i].norm
            if w == "pol" { n = 0.5; k += 1 } else if w.hasPrefix("poltor") { n = 1.5; k += 1 }
            else if let x = nums.first(where: { $0.start == i }) { n = x.value; k = x.end }
            else if i > start, unit(w) == nil { break }
            guard k < t.count, n > 0, let u = unit(t[k].norm) else { break }
            switch u {
            case .seconds(let s): seconds += n * s
            case .days(let d): if n == n.rounded() { days += Int(n) * d } else { seconds += n * Double(d) * 86400 }
            case .months: months += Int(n)
            }
            i = k + 1
            end = i
            if i + 1 < t.count, t[i].norm == "i" {
                if t[i + 1].norm == "pol", case .seconds(let s) = u, i + 2 >= t.count || unit(t[i + 2].norm) == nil { seconds += s / 2; end = i + 2; break }
                i += 1
            } else if nums.first(where: { $0.start == i }) == nil { break }
        }
        return end > start && days < 400 && months < 13 ? (seconds, days, months, end) : nil
    }

    private enum Unit { case seconds(Double), days(Int), months }
    private static func unit(_ w: String) -> Unit? {
        if w.hasPrefix("sekund") { return .seconds(1) }
        if w.hasPrefix("minut") || w == "min" { return .seconds(60) }
        if w == "kwadrans" { return .seconds(900) }
        if w.hasPrefix("godzin") || w == "godz" || w == "h" { return .seconds(3600) }
        if w == "dni" || w.hasPrefix("dzien") { return .days(1) }
        if w.hasPrefix("tydzien") || w.hasPrefix("tygodn") { return .days(7) }
        if w.hasPrefix("miesiac") || w.hasPrefix("miesiec") { return .months }
        return nil
    }

    private static func next(_ d: Int, _ m: Int, _ now: Date, _ c: Calendar) -> Date? {
        guard (1...31).contains(d), (1...12).contains(m) else { return nil }
        let y = c.component(.year, from: now)
        for k in 0...4 {   // 29 lutego trafia się raz na cztery lata
            if let x = c.date(from: DateComponents(year: y + k, month: m, day: d)), c.component(.day, from: x) == d, x >= c.startOfDay(for: now) { return x }
        }
        return nil
    }

    private static let week = [("niedziel", 1), ("poniedzial", 2), ("wtor", 3), ("srode", 4), ("srody", 4), ("sroda", 4), ("czwartek", 5), ("czwartk", 5), ("piatek", 6), ("piatk", 6), ("sobot", 7)]
    private static let months = ["styczni", "luteg", "marca", "kwietni", "maja", "czerwc", "lipc", "sierpni", "wrzesni", "pazdziernik", "listopad", "grudni"]
    private static let dayWords = Dictionary(uniqueKeysWithValues: Lista.dayNames.enumerated().filter { !$0.element.contains(" ") }.map { (String(Parser.fold($0.element)), $0.offset + 1) })
    /// „za kwadrans ósma"
    private static let nominative: [String: Int] = {
        var out = ["trzecia": 3]
        for (k, v) in Parser.ordinals where v != 3 { out[k.hasSuffix("iej") ? String(k.dropLast(3)) + "a" : String(k.dropLast(2)) + "a"] = v }
        return out
    }()
}
