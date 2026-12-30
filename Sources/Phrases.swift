import Foundation

/// Co Pager mówi. Każdy zwrot ma kilka wersji, losowanych tak, żeby ta sama nie padła dwa razy z rzędu.
/// Zdania nie zdradzają płci mówiącego, a liczby są słowami, bo głos czyta je wtedy naturalnie.
enum Phrases {
    enum Kind: String, CaseIterable { case saved, start, alive, noSet, again, which, reps, numbers, giveUp, question, think, noBrain, dunno, noReminder, noTime, nothing, undone, willRemind, remind }

    static let all: [Kind: [String]] = [
        .saved: ["Okej, mam to.", "Jest, zapisane.", "Dobra, wpisane.", "Mam."],
        .start: ["Hej, jestem. Słucham.", "Okej, słucham."],
        .alive: ["Słucham.", "Dalej tu jestem.", "Jestem, słucham."],
        .noSet: ["No, słucham cię.", "Dawaj, co to było?"],
        .again: ["Czekaj, możesz powtórzyć?", "Hm, powiedz to jeszcze raz."],
        .which: ["Okej, a co to było za ćwiczenie?", "Dobra, a jakie ćwiczenie?"],
        .reps: ["Okej, a na ile razy?", "Dobra, a ile razy?"],
        .numbers: ["Okej, a ile kilo i ile razy?", "Dobra, a jaki ciężar i ile razy?"],
        .giveUp: ["Dobra, spróbujmy za chwilę jeszcze raz."],
        .question: ["No, słucham cię."],
        .think: ["Hm, chwila.", "Czekaj, już sprawdzam.", "Moment."],
        .noBrain: ["Tego jeszcze nie wiem. Najpierw pobierz Bielika w aplikacji."],
        .dunno: ["Hm, tego nie wiem.", "Nie mam pojęcia, szczerze."],
        .noReminder: ["Okej, a o czym mam przypomnieć?"],
        .noTime: ["Jasne, tylko powiedz mi jeszcze raz, z godziną."],
        .nothing: ["Nie ma już czego cofnąć."],
        .undone: ["Okej, cofnięte.", "Dobra, usunięte."],
        .willRemind: ["Jasne, przypomnę.", "Okej, dam znać."],
        .remind: ["Hej, przypominam.", "Hej, mała przypominajka."],
    ]
    static let sample = ["Okej, mam to.", "Młotkowe, dwadzieścia na osiem.", "Okej, a na ile razy?"]

    /// Wszystko, co da się przygotować z góry, żeby odpowiedź padała od razu.
    static var fixed: [String] { Kind.allCases.flatMap { all[$0]! } + sample }

    private static var last: [Kind: Int] = [:]
    static func pick(_ k: Kind) -> String {
        let list = all[k]!
        let free = list.indices.filter { list.count == 1 || $0 != last[k] }
        let i = free.randomElement()!
        last[k] = i
        return list[i]
    }

    static func series(_ n: Int) -> String {
        let f = ["pierwsza", "druga", "trzecia", "czwarta", "piąta", "szósta", "siódma", "ósma", "dziewiąta", "dziesiąta"]
        return "Seria \(f.indices.contains(n - 1) ? f[n - 1] : words(n))."
    }

    static func set(_ name: String, kg: Double, reps: Int) -> String {
        "\(name), \(kg == 0 ? "bez ciężaru" : weight(kg)) na \(words(reps))."
    }

    // MARK: Liczby słowami

    static func words(_ n: Int) -> String {
        if n < 0 || n > 999_999 { return String(n) }
        let small = ["zero", "jeden", "dwa", "trzy", "cztery", "pięć", "sześć", "siedem", "osiem", "dziewięć", "dziesięć", "jedenaście", "dwanaście", "trzynaście",
                     "czternaście", "piętnaście", "szesnaście", "siedemnaście", "osiemnaście", "dziewiętnaście"]
        let tens = ["", "", "dwadzieścia", "trzydzieści", "czterdzieści", "pięćdziesiąt", "sześćdziesiąt", "siedemdziesiąt", "osiemdziesiąt", "dziewięćdziesiąt"]
        let hundreds = ["", "sto", "dwieście", "trzysta", "czterysta", "pięćset", "sześćset", "siedemset", "osiemset", "dziewięćset"]
        if n < 20 { return small[n] }
        if n < 100 { return tens[n / 10] + (n % 10 > 0 ? " " + small[n % 10] : "") }
        if n < 1000 { return hundreds[n / 100] + (n % 100 > 0 ? " " + words(n % 100) : "") }
        let t = n / 1000, rest = n % 1000 > 0 ? " " + words(n % 1000) : ""
        let few = (2...4).contains(t % 10) && !(12...14).contains(t % 100)
        return (t == 1 ? "tysiąc" : words(t) + (few ? " tysiące" : " tysięcy")) + rest
    }

    static func weight(_ kg: Double) -> String {
        let whole = Int(kg), part = Int(((kg - Double(whole)) * 100).rounded())
        switch part {
        case 0: return words(whole)
        case 50: return whole == 0 ? "pół" : words(whole) + " i pół"
        case 25 where whole > 0: return words(whole) + " i ćwierć"
        default: return words(whole) + " przecinek " + (part % 10 == 0 ? words(part / 10) : (part < 10 ? "zero " : "") + words(part))
        }
    }

    /// Godzina po „o": 17:30 to „siedemnastej trzydzieści".
    static func hour(_ h: Int, _ m: Int) -> String {
        let f = ["północy", "pierwszej", "drugiej", "trzeciej", "czwartej", "piątej", "szóstej", "siódmej", "ósmej", "dziewiątej", "dziesiątej", "jedenastej", "dwunastej",
                 "trzynastej", "czternastej", "piętnastej", "szesnastej", "siedemnastej", "osiemnastej", "dziewiętnastej", "dwudziestej", "dwudziestej pierwszej",
                 "dwudziestej drugiej", "dwudziestej trzeciej"]
        guard f.indices.contains(h), (0..<60).contains(m) else { return "\(h):\(m)" }
        if h == 0, m > 0 { return "zero " + (m < 10 ? "zero " : "") + words(m) }
        return f[h] + (m == 0 ? "" : (m < 10 ? " zero " : " ") + words(m))
    }

    /// Tekst od użytkownika (treść przypomnienia): cyfry na słowa i kropka na końcu.
    static func spoken(_ text: String) -> String {
        var out = "", c = Array(text)[...]
        func digits() -> String { var d = ""; while let x = c.first, x.isASCII, x.isNumber { d.append(x); c.removeFirst() }; return d }
        while let x = c.first {
            guard x.isASCII, x.isNumber else { out.append(x); c.removeFirst(); continue }
            let a = digits(), next = c.dropFirst().first
            let followed = next.map { $0.isASCII && $0.isNumber } ?? false
            guard a.count <= 6, let n = Int(a) else { out += a.map { words(Int(String($0))!) }.joined(separator: " "); continue }
            if followed, c.first == ":", n < 24 {
                c.removeFirst()
                let b = digits()
                out += Int(b).map { $0 < 60 ? hour(n, $0) : "\(words(n)) \(words($0))" } ?? b
            } else if followed, c.first == "," || c.first == "." {
                c.removeFirst()
                let b = digits()
                out += Double("\(a).\(b)").map(weight) ?? a
            } else { out += words(n) }
        }
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = out.first else { return "" }
        out = first.uppercased() + out.dropFirst()
        return ".!?".contains(out.last!) ? out : out + "."
    }
}
