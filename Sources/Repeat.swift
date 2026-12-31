import Foundation

/// Przypomnienia powtarzane: „codziennie o 17", „w poniedziałki i czwartki o 9", „w dni robocze o 8 i o 20".
struct RepeatEntry: Equatable {
    var days: [Int]          // dni tygodnia jak w kalendarzu: 1 to niedziela
    var minutes: [Int]       // pory liczone w minutach od północy
    var text: String
    var pulses: Int?
    var strange = false      // „co drugi dzień": lepiej powiedzieć, że nie umiem, niż ustawić coś innego
}

enum Repeat {
    static let all = Array(1...7), work = Array(2...6)
    private static let stems = [("niedziel", 1), ("poniedzial", 2), ("wtor", 3), ("srod", 4), ("czwartk", 5), ("czwartek", 5), ("piatk", 6), ("piatek", 6), ("sobot", 7)]
    private static let plural: Set<String> = ["poniedzialki", "wtorki", "srody", "czwartki", "piatki", "soboty"]
    private static let names = ["niedziele", "poniedziałki", "wtorki", "środy", "czwartki", "piątki", "soboty"]
    private static let filler: Set<String> = ["mi", "o", "prosze", "zeby", "zebym", "aby", "ze", "i", "przypominaj", "przypominac", "przypomnij", "przypomniec", "zapisz", "dodaj", "ustaw", "przypomnienie"]

    /// Nil, gdy w zdaniu nie ma mowy o powtarzaniu.
    static func parse(_ text: String, _ now: Date, _ c: Calendar = .current) -> RepeatEntry? {
        let first = Parser.tokens(text), buzz = Parser.vibration(first), t = buzz?.rest ?? first, w = t.map(\.norm)
        var used = Set<Int>(), days = Set<Int>(), strange = false, weekly = false
        func after(_ i: Int, _ stem: String) -> Bool { i + 1 < w.count && w[i + 1].hasPrefix(stem) }
        for i in w.indices {
            let x = w[i], every = x == "co" || x.hasPrefix("kazd")
            if x.hasPrefix("codzien") { days.formUnion(all); used.insert(i) }
            else if every, after(i, "dzien") || after(i, "dnia") { days.formUnion(all); used.formUnion([i, i + 1]) }
            else if x == "co", after(i, "drug") || after(i, "trzec") { strange = true }
            else if x == "co", i + 2 < w.count, Parser.numbers([t[i + 1]]).count == 1 { strange = true }
            else if x == "co", after(i, "godzin") || after(i, "minut") || after(i, "miesia") || after(i, "rok") { strange = true }
            else if x == "co", after(i, "tydzien") { weekly = true; used.formUnion([i, i + 1]) }
            else if x == "dni", after(i, "robocz") || after(i, "powszed") { days.formUnion(work); used.formUnion([i, i + 1]) }
            else if x == "w", after(i, "tygodniu") { days.formUnion(work); used.formUnion([i, i + 1]) }
            else if x == "weekendy" || (every && after(i, "weekend")) { days.formUnion([7, 1]); used.insert(i); if every { used.insert(i + 1) } }
        }
        // Dni tygodnia liczą się wszystkie, gdy choć jeden jest w liczbie mnogiej albo po „co", „każdy".
        let named = w.indices.compactMap { i in stems.first { w[i].hasPrefix($0.0) }.map { (i, $0.1) } }
        let marked = weekly || named.contains { (i, _) in
            plural.contains(w[i]) || (w[i] == "niedziele" && !t[i].raw.lowercased().hasSuffix("ę")) || (i > 0 && (w[i - 1] == "co" || w[i - 1].hasPrefix("kazd")))
        }
        if marked { for (i, d) in named { days.insert(d); used.insert(i); if i > 0, w[i - 1] == "co" || w[i - 1].hasPrefix("kazd") { used.insert(i - 1) } } }
        if weekly, days.isEmpty { days.insert(c.component(.weekday, from: now)) }
        guard strange || !days.isEmpty else { return nil }

        var minutes: [Int] = [], end = -1
        for i in w.indices where !used.contains(i) && (w[i] == "o" || (w[i] == "i" && i == end)) {
            guard var (m, next) = time(t, i + 1) else { continue }
            var late = false, early = false
            if next < w.count {
                if w[next] == "wieczorem" { late = true; next += 1 }
                else if w[next] == "rano" { early = true; next += 1 }
                else if w[next] == "po", after(next, "poludni") { late = true; next += 2 }
            }
            if m < 720, late || (m < 420 && !early) { m += 720 }   // „o 5" to 17, chyba że padło „rano"
            minutes.append(m % 1440)
            used.formUnion(i..<next)
            end = next
        }
        // Przyimki i spójniki, które zostały po wyciętych dniach i godzinach.
        for i in w.indices where !used.contains(i) && ["w", "we", "i", "oraz", "na"].contains(w[i]) && (i + 1 == w.count || used.contains(i + 1)) { used.insert(i) }
        let rest = w.indices.filter { !used.contains($0) }.map { t[$0] }.drop { filler.contains($0.norm) && $0.norm != "o" }
        return RepeatEntry(days: days.sorted(), minutes: Array(Set(minutes)).sorted(), text: rest.isEmpty ? "przypomnienie" : rest.map(\.raw).joined(separator: " "), pulses: buzz?.pulses, strange: strange)
    }

    /// Godzina od podanego miejsca i pierwszy wyraz za nią.
    private static func time(_ t: [Token], _ i: Int) -> (Int, Int)? {
        guard i < t.count else { return nil }
        let nums = Parser.numbers(t), x = t[i].norm
        var h: Int?, m = 0, end = i + 1
        if x == "dwudziestej" { h = 20; if end < t.count, let e = Parser.ordinals[t[end].norm], e <= 3 { h = 20 + e; end += 1 } }
        else if let o = Parser.ordinals[x] { h = o }
        else if x.contains(".") { let p = x.split(separator: ".").compactMap { Int($0) }; if p.count == 2, p[1] < 60 { h = p[0]; m = p[1] } }
        else if let n = nums.first(where: { $0.start == i }) { h = Int(n.value); end = n.end }
        guard let hour = h, (0...23).contains(hour) else { return nil }
        if let n = nums.first(where: { $0.start == end }), (0...59).contains(n.value), n.value >= 10 || t[end].colon { m = Int(n.value); end = n.end }
        return (hour * 60 + m, end)
    }

    static func next(_ days: [Int], _ minute: Int, after: Date, _ c: Calendar = .current) -> Date? {
        (0...7).lazy.compactMap { k -> Date? in
            guard let d = c.date(byAdding: .day, value: k, to: c.startOfDay(for: after)), days.contains(c.component(.weekday, from: d)),
                  let at = c.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: d), at > after else { return nil }
            return at
        }.first
    }

    /// Kolejne terminy z najbliższych dni, a gdy żaden nie wypada, chociaż ten najbliższy.
    static func upcoming(_ days: [Int], _ minute: Int, _ now: Date, within: Int = 3, _ c: Calendar = .current) -> [Date] {
        var out: [Date] = [], at = now
        while let d = next(days, minute, after: at, c), out.isEmpty || d.timeIntervalSince(now) < Double(within) * 86400 { out.append(d); at = d }
        return out
    }

    /// „codziennie", „w dni robocze", „w poniedziałki i czwartki".
    static func label(_ days: [Int]) -> String {
        if days == all { return "codziennie" }
        if days == work { return "w dni robocze" }
        if days == [1, 7] { return "w weekendy" }
        let n = days.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.map { names[$0 - 1] }
        return (n.first == "wtorki" ? "we " : "w ") + (n.count > 1 ? n.dropLast().joined(separator: ", ") + " i " + n.last! : n.first ?? "")
    }
    static func say(_ days: [Int], _ minutes: [Int]) -> String {
        label(days) + " " + minutes.map { String(format: "o %d:%02d", $0 / 60, $0 % 60) }.joined(separator: " i ")
    }
}
