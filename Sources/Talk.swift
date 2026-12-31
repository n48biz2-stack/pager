import Foundation

/// Co Bielik dostaje do ręki i co z jego odpowiedzi wolno powiedzieć na głos. Bez iOS, żeby dało się to testować osobno.
/// Liczby zawsze pochodzą z zapisanych serii: odpowiedź z liczbą, której w danych nie ma, jest odrzucana.
struct Best: Equatable { let day: Date; let id: String; let kg: Double; let reps: Int }

enum Talk {
    /// Upper A z 28.12.2026, sprzed Pagera.
    static let before = "ua1 90 6,ua2 93 8,ua3 141 6,ua4 0 7,ua5 12.5 12,ua6 17.5 8,ua7 50 11,ua8 23 10,ua9 67 8,ua10 0 18,ua11 0 18"

    enum Plan1: Equatable { case say(String), model(String) }

    /// Najlepsza seria każdego ćwiczenia z każdego dnia, od najstarszej.
    static func best(_ lines: [String], calendar: Calendar = .current) -> [Best] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pl_PL"); f.timeZone = calendar.timeZone; f.dateFormat = "yyyy-MM-dd"
        let full = DateFormatter()
        full.locale = f.locale; full.timeZone = f.timeZone; full.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var out: [Best] = []
        func add(_ b: Best) {
            if let i = out.firstIndex(where: { $0.day == b.day && $0.id == b.id }) {
                if (b.kg, b.reps) > (out[i].kg, out[i].reps) { out[i] = b }
            } else { out.append(b) }
        }
        if let d = f.date(from: "2026-12-28") {
            for x in before.split(separator: ",") { let p = x.split(separator: " "); add(Best(day: d, id: String(p[0]), kg: Double(p[1])!, reps: Int(p[2])!)) }
        }
        for l in lines {
            let p = l.components(separatedBy: " | ")
            guard p.count == 4, Plan.find(p[1]) != nil, let when = full.date(from: p[0]), let d = f.date(from: Board.day(when, calendar)) else { continue }
            let n = p[3].components(separatedBy: " x ")
            guard n.count == 2, let kg = Double(n[0].replacingOccurrences(of: ",", with: ".")), let reps = Int(n[1]) else { continue }
            add(Best(day: d, id: p[1], kg: kg, reps: reps))
        }
        return out.sorted { $0.day < $1.day }
    }

    static func ago(_ day: Date, _ now: Date, _ calendar: Calendar) -> String {
        let n = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: now.addingTimeInterval(-Double(Board.turn) * 3600))).day ?? 0
        return n <= 0 ? "dziś" : n == 1 ? "wczoraj" : "\(n) dni temu"
    }

    static func amount(_ b: Best) -> String { (b.kg == 0 ? "bez ciężaru" : Parser.show(b.kg)) + " na \(b.reps)" }

    /// Pytania o serie dostają odpowiedź od razu, prosto z zapisu. Do Bielika idzie tylko zwykła rozmowa.
    static func plan(_ question: String, lines: [String], preference: [String], now: Date, calendar: Calendar = .current) -> Plan1 {
        let words = Parser.tokens(question).map(\.norm), all = best(lines, calendar: calendar).filter { $0.day <= now }
        func has(_ stems: String...) -> Bool { words.contains { w in stems.contains { w.hasPrefix($0) } } }
        let growth = has("przodu", "postep", "progres", "poprawi", "lepiej", "wiecej", "rosn", "urosl"), record = has("rekord", "najwiec", "max", "maks"), when = has("kiedy")
        let asks = growth || record || when || has("ile", "ostatni", "seri", "ciezar", "robilem", "zrobilem", "jaki", "jaka")
        if asks, let e = Plan.match(words, preference: preference) {
            // Ta sama nazwa bywa w dwóch treningach: bierzemy ten, w którym są dane.
            let name = Plan.spoken(e), same = Plan.all.filter { Plan.spoken($0) == name }.map(\.id)
            let mine = all.filter { $0.id == e.id }, found = mine.isEmpty ? all.filter { same.contains($0.id) } : mine
            guard let last = found.last else { return .say("\(name)? Nie mam jeszcze żadnej serii.") }
            if when { return .say(ago(last.day, now, calendar) + ", " + amount(last) + ".") }
            if record { return .say(amount(found.max { ($0.kg, $0.reps) < ($1.kg, $1.reps) }!) + ".") }
            if growth {
                guard found.count > 1 else { return .say("Mam dopiero jeden trening, " + amount(last) + ".") }
                let prev = found[found.count - 2], kg = last.kg - prev.kg, reps = last.reps - prev.reps
                if kg != 0 { return .say(kg > 0 ? "Tak, o \(Parser.show(kg)) kg." : "Nie, o \(Parser.show(-kg)) kg mniej niż wcześniej.") }
                if reps != 0 { return .say("Ciężar ten sam, powtórzeń \(reps > 0 ? "więcej" : "mniej") o \(abs(reps)).") }
                return .say("Tyle samo co wcześniej, " + amount(last) + ".")
            }
            return .say(amount(last) + ", " + ago(last.day, now, calendar) + ".")
        }
        if asks, has("dzis") {
            let today = all.filter { calendar.isDate($0.day, inSameDayAs: now.addingTimeInterval(-Double(Board.turn) * 3600)) }
            guard !today.isEmpty else { return .say("Dziś jeszcze nic.") }
            return .say(today.compactMap { b in Plan.find(b.id).map { "\(Plan.spoken($0)), \(amount(b))." } }.joined(separator: " "))
        }
        return .model("Jesteś Pagerem, moim asystentem na siłowni. Mów po ludzku, jednym krótkim zdaniem. \(question)")
    }

    /// Najwyżej dwa zdania, bez działań w nawiasach, gwiazdek i skrótów, których głos nie przeczyta.
    static func clean(_ text: String) -> [String] {
        var s = text.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "[*#_`\"„”]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)\\bkg\\b", with: "kilo", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s*%", with: " procent", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).replacingOccurrences(of: " ([.,!?])", with: "$1", options: .regularExpression)
        var out: [String] = [], cur = ""
        let c = Array(s)
        for (i, x) in c.enumerated() {
            cur.append(x)
            if ".!?".contains(x), i + 1 == c.count || c[i + 1] == " " { out.append(cur.trimmingCharacters(in: .whitespaces)); cur = "" }
        }
        // Urwany ogon tylko wtedy, gdy nie ma ani jednego pełnego zdania.
        if out.isEmpty, !cur.trimmingCharacters(in: .whitespaces).isEmpty { out = [cur.trimmingCharacters(in: .whitespaces)] }
        return Array(out.filter { $0.contains { $0.isLetter } }.prefix(2))
    }

    /// Czy każda liczba z odpowiedzi jest w danych albo jest różnicą dwóch liczb z danych.
    static func honest(_ answer: String, facts: String) -> Bool {
        func nums(_ s: String) -> [Double] { Parser.numbers(Parser.tokens(s)).map(\.value) }
        let known = nums(facts)
        return nums(answer).allSatisfy { n in n == 1 || known.contains(n) || known.contains { a in known.contains { b in abs(a - b - n) < 0.001 } } }
    }
}
