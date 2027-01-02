import Foundation

/// Zamiana usłyszanego tekstu na serię albo przypomnienie. Bez iOS, żeby dało się to testować osobno.
struct Token { let raw: String; let norm: String; let colon: Bool }

struct Exercise {
    let id: String, number: Int, name: String
    let aliases: [[String]]          // każdy alias: wszystkie początki słów muszą paść
    var bodyweight = false
    var workout: String { String(id.prefix(2)) }
}

struct SetEntry: Equatable { let id: String; let kg: Double; let reps: Int }
struct ReminderEntry: Equatable { let date: Date; let text: String; var pulses: Int? = nil }

/// Czego zabrakło w serii, żeby dopytać tylko o to.
enum Missing: String, Equatable { case name = "ćwiczenie", reps = "powtórzenia", numbers = "ciężar i powtórzenia", all = "wszystko" }

enum Command: String, CaseIterable { case set = "zapisz seri", undo = "cofnij seri", remind = "przypomnij", ask = "pager" }

enum Plan {
    static let order = ["ua", "la", "ub", "lb"]
    static let all: [Exercise] = [
        Exercise(id: "ua1", number: 1, name: "Wyciskanie na skosie", aliases: [["wycisk", "skos"], ["skos"], ["wycisk"]]),
        Exercise(id: "ua2", number: 2, name: "Wiosłowanie", aliases: [["wiosl"]]),
        Exercise(id: "ua3", number: 3, name: "Rozpiętki na maszynie", aliases: [["rozpiet", "maszyn"], ["rozpiet"]]),
        Exercise(id: "ua4", number: 4, name: "Podciąganie podchwytem", aliases: [["podciag", "podchwyt"], ["podciag"], ["podchwyt"]], bodyweight: true),
        Exercise(id: "ua5", number: 5, name: "Wznosy bokiem", aliases: [["wznos", "bok"], ["wznos"], ["bokiem"]]),
        Exercise(id: "ua6", number: 6, name: "Uginanie młotkowe", aliases: [["mlotk"]]),
        Exercise(id: "ua7", number: 7, name: "Triceps nad głową", aliases: [["tricep", "glow"], ["tricep"]]),
        Exercise(id: "ua8", number: 8, name: "Biceps jednorącz", aliases: [["bicep", "jednor"], ["bicep", "wyciag"], ["bicep"]]),
        Exercise(id: "ua9", number: 9, name: "Tył barku", aliases: [["tyl", "bark"], ["bark"]]),
        Exercise(id: "ua10", number: 10, name: "Przód szyi", aliases: [["przod", "szy"]], bodyweight: true),
        Exercise(id: "ua11", number: 11, name: "Tył szyi", aliases: [["tyl", "szy"]], bodyweight: true),
        Exercise(id: "la1", number: 12, name: "Przysiad", aliases: [["przysiad"]]),
        Exercise(id: "la2", number: 13, name: "Ławka rzymska", aliases: [["wyprost", "rzymsk"], ["rzymsk"], ["wyprost"]], bodyweight: true),
        Exercise(id: "la3", number: 14, name: "Brzuch na wyciągu", aliases: [["brzuch"]]),
        Exercise(id: "la4", number: 15, name: "Wspięcia jednonóż", aliases: [["wspiec", "jednon"], ["wspiec"], ["lydk"]]),
        Exercise(id: "la5", number: 16, name: "Prostowanie nogi jednonóż", aliases: [["prostow", "jednon"], ["prostow"]]),
        Exercise(id: "la6", number: 17, name: "Uginanie nóg", aliases: [["ugin", "nog", "siedz"], ["ugin", "nog"], ["dwuglow"]]),
        Exercise(id: "la7", number: 18, name: "Przywodzenie ud", aliases: [["przywodz"]]),
        Exercise(id: "ub1", number: 19, name: "Wyciskanie na maszynie", aliases: [["wycisk", "maszyn"], ["wycisk"]]),
        Exercise(id: "ub2", number: 20, name: "Ściąganie drążka", aliases: [["sciag", "drazk"], ["sciag"], ["nachwyt"]]),
        Exercise(id: "ub3", number: 21, name: "Rozpiętki na wyciągu", aliases: [["rozpiet", "wyciag"], ["rozpiet", "dol"], ["rozpiet"]]),
        Exercise(id: "ub4", number: 22, name: "Narciarz", aliases: [["narciar"]]),
        Exercise(id: "ub5", number: 23, name: "Wyciskanie nad głowę", aliases: [["wycisk", "glow"], ["wycisk", "nad"], ["ohp"], ["zolnier"]]),
        Exercise(id: "ub6", number: 24, name: "Szrugsy", aliases: [["szrug"], ["shrug"], ["szrak"]]),
        Exercise(id: "ub7", number: 25, name: "Tył barku", aliases: [["tyl", "bark"], ["bark"]]),
        Exercise(id: "ub8", number: 26, name: "Triceps jednorącz", aliases: [["tricep", "jednor"], ["tricep"]]),
        Exercise(id: "ub9", number: 27, name: "Biceps na modlitewniku", aliases: [["bicep", "modlit"], ["modlit"], ["bicep"]]),
        Exercise(id: "ub10", number: 28, name: "Przód szyi", aliases: [["przod", "szy"]], bodyweight: true),
        Exercise(id: "ub11", number: 29, name: "Tył szyi", aliases: [["tyl", "szy"]], bodyweight: true),
        Exercise(id: "lb1", number: 30, name: "Martwy ciąg rumuński", aliases: [["martw"], ["rumun"], ["rdl"]]),
        Exercise(id: "lb2", number: 31, name: "Suwnica jednonóż", aliases: [["suwnic"]]),
        Exercise(id: "lb3", number: 32, name: "Palce stóp do drążka", aliases: [["palc", "drazk"], ["palc", "stop"]], bodyweight: true),
        Exercise(id: "lb4", number: 33, name: "Wspięcia na suwnicy", aliases: [["wspiec", "suwnic"], ["wspiec"], ["lydk"]]),
        Exercise(id: "lb5", number: 34, name: "Uginanie nogi jednonóż", aliases: [["ugin", "nog", "jednon", "siedz"], ["ugin", "nog", "jednon"], ["ugin", "nog"], ["dwuglow"]]),
        Exercise(id: "lb6", number: 35, name: "Prostowanie nóg", aliases: [["prostow", "siedz"], ["prostow"]]),
        Exercise(id: "lb7", number: 36, name: "Odwodzenie ud", aliases: [["odwodz"]]),
    ]
    static func find(_ id: String) -> Exercise? { all.first { $0.id == id } }

    /// Kolejność, w której rozstrzygamy ćwiczenia o tej samej nazwie: bieżący trening, a gdy go nie ma, następny po ostatnim.
    static func preference(current: String?, last: String) -> [String] {
        let from = current.flatMap { order.firstIndex(of: $0) } ?? ((order.firstIndex(of: last) ?? 0) + 1) % 4
        return (0..<4).map { order[(from + $0) % 4] }
    }

    /// Nazwy tak, jak się je mówi na siłowni.
    static let short: [String: String] = [
        "ua1": "Skos", "ua2": "Wiosło", "ua3": "Rozpiętki", "ua4": "Podchwyt", "ua5": "Wznosy bokiem", "ua6": "Młotkowe", "ua7": "Triceps nad głową", "ua8": "Biceps",
        "la3": "Brzuch", "la4": "Wspięcia", "la5": "Prostowanie nogi", "la7": "Przywodzenie", "ub2": "Ściąganie", "ub3": "Rozpiętki",
        "ub5": "Wyciskanie nad głowę", "ub8": "Triceps", "ub9": "Modlitewnik", "lb1": "Martwy ciąg", "lb2": "Suwnica", "lb3": "Palce do drążka", "lb4": "Wspięcia",
        "lb5": "Uginanie nogi", "lb7": "Odwodzenie",
    ]
    static func spoken(_ e: Exercise) -> String { short[e.id] ?? e.name }

    /// Podpowiedzi dla rozpoznawania mowy.
    static var hints: [String] {
        Array(Set(all.map(\.name) + all.map(spoken) + ["młotkowanie", "młotki", "młotkowanie 100 na 5", "wiosło 90 na 7", "przysiad 120 na 5", "na ile razy"])).sorted()
    }

    static func match(_ words: [String], preference: [String]) -> Exercise? {
        find(preference) { stem in words.contains { $0.hasPrefix(stem) } } ?? {
            // Rozpoznawanie przekręca rzadkie słowa („motkowanie", „młot kowanie"), więc dopiero teraz porównujemy brzmienie.
            let plain = words.filter { w in !w.contains { $0.isNumber } }
            let heard = (plain + zip(plain, plain.dropFirst()).map { $0 + $1 }).map(sound)
            return find(preference) { stem in let s = sound(stem); return heard.contains { near(s, $0) } }
        }()
    }

    /// Ćwiczenia, do których wypowiedziana nazwa pasuje równie dobrze: samo „wyciskanie" to i skos, i maszyna.
    static func ties(_ words: [String]) -> [Exercise] {
        let hits = all.map { e in (e, e.aliases.filter { $0.allSatisfy { s in words.contains { $0.hasPrefix(s) } } }.map(\.count).max() ?? 0) }
        let top = hits.map(\.1).max() ?? 0
        return top == 0 ? [] : hits.filter { $0.1 == top }.map(\.0)
    }

    /// Ćwiczenia, z którymi to najłatwiej pomylić, bo mają wspólną krótką nazwę.
    static func rivals(_ id: String) -> [Exercise] {
        guard let e = find(id) else { return [] }
        let short = e.aliases.filter { $0.count == 1 }
        return all.filter { o in o.id != id && o.aliases.contains { short.contains($0) } }
    }

    /// „to było na maszynie": najpierw sąsiad o podobnej nazwie, dopiero potem dowolne ćwiczenie.
    static func correction(_ words: [String], from id: String, preference: [String]) -> Exercise? {
        func has(_ stem: String) -> Bool { words.contains { $0.hasPrefix(stem) } }
        let shared = Set(find(id)?.aliases.flatMap { $0 } ?? [])
        let near = rivals(id).map { o in (o, Set(o.aliases.flatMap { $0 }).subtracting(shared).filter(has).count) }.filter { $0.1 > 0 }
        if let top = near.map(\.1).max() { return near.first { $0.1 == top }?.0 }
        return match(words, preference: preference).flatMap { $0.id == id ? nil : $0 }
    }

    static func sound(_ w: String) -> [Character] {
        var s = w
        for (a, b) in [("rz", "z"), ("sz", "s"), ("cz", "c"), ("ch", "h")] { s = s.replacingOccurrences(of: a, with: b) }
        let map: [Character: Character] = ["w": "f", "d": "t", "b": "p", "g": "k", "z": "s", "y": "i", "u": "o"]
        var out: [Character] = []
        for c in s { let x = map[c] ?? c; if out.last != x { out.append(x) } }
        return out
    }

    /// Czy słowo zaczyna się prawie tak jak wzór: jedna różnica od pięciu głosek w górę, dwie od ośmiu.
    static func near(_ stem: [Character], _ word: [Character]) -> Bool {
        let allowed = stem.count >= 8 ? 2 : stem.count >= 5 ? 1 : 0
        if allowed == 0 { return word.starts(with: stem) }
        var row = Array(0...stem.count)
        if row[stem.count] <= allowed { return true }
        for c in word.prefix(stem.count + allowed) {
            var next = [row[0] + 1]
            for j in 1...stem.count { next.append(min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (stem[j - 1] == c ? 0 : 1))) }
            row = next
            if row[stem.count] <= allowed { return true }
        }
        return false
    }

    private static func find(_ preference: [String], _ has: (String) -> Bool) -> Exercise? {
        var best: (Exercise, Int, Int)?
        for e in all {
            let hits = e.aliases.filter { $0.allSatisfy(has) }.map(\.count).max() ?? 0
            guard hits > 0 else { continue }
            let rank = preference.firstIndex(of: e.workout) ?? 9
            if let b = best, hits < b.1 || (hits == b.1 && rank >= b.2) { continue }
            best = (e, hits, rank)
        }
        return best?.0
    }
}

enum Parser {
    // MARK: Tekst

    /// Małe litery bez ogonków, znak w znak, żeby pozycje zgadzały się z oryginałem.
    static func fold(_ s: String) -> [Character] {
        let map: [Character: Character] = ["ą": "a", "ć": "c", "ę": "e", "ł": "l", "ń": "n", "ó": "o", "ś": "s", "ź": "z", "ż": "z"]
        return s.map { c in
            let l = c.lowercased().first ?? c
            return map[l] ?? l
        }
    }

    /// Ostatnie polecenie w tekście i to, co padło po nim.
    static func command(in text: String) -> (Command, String)? {
        let raw = Array(text), low = fold(text)
        var found: (Command, Int, Int)?
        for c in Command.allCases where c != .ask {
            let p = Array(c.rawValue)
            guard low.count >= p.count else { continue }
            for i in stride(from: low.count - p.count, through: 0, by: -1) where Array(low[i..<(i + p.count)]) == p {
                // Samo „przypomnij mi" pada w zwykłych rozmowach, więc musi je poprzedzać imię aplikacji.
                if c == .remind, !calledByName(low[..<i]) { continue }
                if i > (found?.1 ?? -1) { found = (c, i, i + p.count) }
                break
            }
        }
        guard let f = found else { return question(raw, low) }
        var i = f.2
        while i < raw.count, !raw[i].isWhitespace { i += 1 }
        var rest = String(raw[min(i, raw.count)...]).trimmingCharacters(in: .whitespaces)
        if f.0 == .remind {
            if rest.lowercased() == "mi" { rest = "" }
            else if rest.lowercased().hasPrefix("mi ") { rest = String(rest.dropFirst(3)).trimmingCharacters(in: .whitespaces) }
        }
        return (f.0, rest)
    }

    /// Samo imię i to, co po nim, to pytanie do Bielika.
    private static func question(_ raw: [Character], _ low: [Character]) -> (Command, String)? {
        var i = low.count
        while i > 0 {
            while i > 0, !low[i - 1].isLetter { i -= 1 }
            let end = i
            while i > 0, low[i - 1].isLetter { i -= 1 }
            if end > i, isName(String(low[i..<end])) {
                return (.ask, String(raw[min(end, raw.count)...]).trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?")))
            }
        }
        return nil
    }

    /// „Pager" bywa zapisywane różnie, zależnie od wymowy.
    private static func calledByName(_ before: ArraySlice<Character>) -> Bool {
        isName(String(before.reversed().drop { !$0.isLetter }.prefix { $0.isLetter }.reversed()))
    }

    private static func isName(_ word: String) -> Bool {
        ["pager", "pagier", "pejdz", "pejg", "pejdg", "pejer", "padzer", "pedzer", "peger"].contains { word.hasPrefix($0) }
    }

    static func tokens(_ s: String) -> [Token] {
        let raw = Array(s)
        var out: [Token] = [], cur: [Character] = [], colon = false
        func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
        func flush() {
            if !cur.isEmpty { out.append(Token(raw: String(cur), norm: String(fold(String(cur))), colon: colon)); colon = false }
            cur = []
        }
        for (i, c) in raw.enumerated() {
            let digitAround = i > 0 && i + 1 < raw.count && isDigit(raw[i - 1]) && isDigit(raw[i + 1])
            if (c == "," || c == ".") && digitAround { cur.append("."); continue }
            if c == ":" && digitAround { flush(); colon = true; continue }
            if c == "/" && digitAround && raw[i - 1] == "1" && raw[i + 1] == "2" { cur.append(c); continue }
            guard c.isLetter || c.isNumber else { flush(); continue }
            if let l = cur.last, l != ".", l != "/", isDigit(l) != isDigit(c) { flush() }
            cur.append(c)
        }
        flush()
        return out
    }

    // MARK: Liczby

    private static let units = ["zero": 0, "jeden": 1, "jedna": 1, "jedno": 1, "raz": 1, "dwa": 2, "dwie": 2, "trzy": 3, "cztery": 4, "piec": 5, "szesc": 6, "siedem": 7, "osiem": 8, "dziewiec": 9, "dwojke": 2, "trojke": 3, "czworke": 4, "piatke": 5, "szostke": 6, "siodemke": 7, "osemke": 8, "dziewiatke": 9]
    private static let teens = ["dziesiec": 10, "jedenascie": 11, "dwanascie": 12, "trzynascie": 13, "czternascie": 14, "pietnascie": 15, "szesnascie": 16, "siedemnascie": 17, "osiemnascie": 18, "dziewietnascie": 19, "dziesiatke": 10]
    private static let tens = ["dwadziescia": 20, "trzydziesci": 30, "czterdziesci": 40, "piecdziesiat": 50, "szescdziesiat": 60, "siedemdziesiat": 70, "osiemdziesiat": 80, "dziewiecdziesiat": 90]
    private static let hundreds = ["sto": 100, "stu": 100, "setka": 100, "setke": 100, "stowka": 100, "stowke": 100, "dwiescie": 200, "trzysta": 300, "czterysta": 400, "piecset": 500]

    struct Num { let value: Double; let start: Int; let end: Int }

    static func numbers(_ t: [Token]) -> [Num] {
        var out: [Num] = [], i = 0
        while i < t.count {
            var v: Double?, j = i
            if let d = Double(t[i].norm) { v = d; j = i + 1 }
            else {
                if let h = hundreds[t[j].norm] { v = Double(h); j += 1 }
                if j < t.count, let x = teens[t[j].norm] { v = (v ?? 0) + Double(x); j += 1 }
                else {
                    if j < t.count, let x = tens[t[j].norm] { v = (v ?? 0) + Double(x); j += 1 }
                    if j < t.count, let x = units[t[j].norm], x > 0 || v == nil { v = (v ?? 0) + Double(x); j += 1 }
                }
            }
            guard var n = v else { i += 1; continue }
            if j + 1 < t.count, t[j].norm == "i", t[j + 1].norm == "pol" { n += 0.5; j += 2 }
            else if j < t.count, t[j].norm == "1/2" { n += 0.5; j += 1 }
            // „na pięć raz" to pięć powtórzeń, nie jedno.
            if t[i].norm == "raz", out.last?.end == i { i = j; continue }
            out.append(Num(value: n, start: i, end: j))
            i = j
        }
        return out
    }

    // MARK: Seria

    /// Ćwiczenie z nazwy albo numeru, a gdy nie padło, to ostatnio robione.
    /// `patient`: minęła dłuższa cisza, więc samo „105" to najpewniej „100 na 5" sklejone przez rozpoznawanie.
    static func set(_ text: String, preference: [String], recent: String?, patient: Bool = false, usual: [String: Double] = [:]) -> SetEntry? {
        let t = tokens(text), nums = numbers(t)
        guard let last = nums.last else { return nil }
        let words = t.map(\.norm)
        var e = Plan.match(words, preference: preference)
        if e == nil, nums.count >= 3 {
            let n = nums[nums.count - 3].value
            e = Plan.all.first { Double($0.number) == n }
        }
        guard let ex = e ?? recent.flatMap(Plan.find) else { return nil }
        let kg: Double
        if patient, nums.count == 1, !ex.bodyweight, last.value > 100, last.value < 400, last.value == last.value.rounded(), (1...9).contains(Int(last.value) % 100) {
            return SetEntry(id: ex.id, kg: Double(Int(last.value) / 100 * 100), reps: Int(last.value) % 100)
        }
        if nums.count >= 2 { kg = nums[nums.count - 2].value }
        else if ex.bodyweight || words.contains("bez") { kg = 0 }
        else { return nil }
        let reps = Int(last.value)
        guard (0...500).contains(kg), (1...50).contains(reps) else { return nil }
        // Gdy nazwa pasuje do kilku ćwiczeń, a ciężar jest o wiele za duży na wybrane i zwykły dla innego, chodzi o to drugie.
        if e != nil, let u = usual[ex.id], u > 0, kg > u * 1.25 {
            let fit = Plan.ties(words).filter { $0.id != ex.id }.compactMap { o in usual[o.id].map { (o.id, abs(kg / max($0, 1) - 1)) } }.filter { $0.1 <= 0.2 }.min { $0.1 < $1.1 }
            if let fit { return SetEntry(id: fit.0, kg: kg, reps: reps) }
        }
        return SetEntry(id: ex.id, kg: kg, reps: reps)
    }

    /// „Popraw na maszynę", „to było na maszynie", „popraw na 140 na 8": nowa wersja ostatniej serii.
    static func fix(_ text: String, last: SetEntry, preference: [String]) -> SetEntry? {
        let t = tokens(text), w = t.map(\.norm), nums = numbers(t)
        let starts = w.first.map { $0.hasPrefix("popraw") || $0.hasPrefix("zmien") } ?? false
        let was = zip(w, w.dropFirst()).contains { ($0 == "to" && $1.hasPrefix("byl")) || ($0.hasPrefix("mial") && $1 == "byc") }
        guard starts || was, !w.contains("kiedy"), !w.contains("ile") else { return nil }
        var out = last
        if let e = Plan.correction(w, from: last.id, preference: preference) { out = SetEntry(id: e.id, kg: out.kg, reps: out.reps) }
        func has(_ s: [String]) -> Bool { w.contains { x in s.contains { x.hasPrefix($0) } } }
        if nums.count == 2 { out = SetEntry(id: out.id, kg: nums[0].value, reps: Int(nums[1].value)) }
        else if nums.count == 1, has(["powtorz", "razy"]) { out = SetEntry(id: out.id, kg: out.kg, reps: Int(nums[0].value)) }
        else if nums.count == 1, has(["ciezar", "kilo", "kg"]) { out = SetEntry(id: out.id, kg: nums[0].value, reps: out.reps) }
        guard out != last, (0...500).contains(out.kg), (1...50).contains(out.reps) else { return nil }
        return out
    }

    static func missing(_ text: String, preference: [String], recent: String?) -> Missing {
        let t = tokens(text), n = numbers(t).count
        let named = Plan.match(t.map(\.norm), preference: preference) != nil || (n > 0 && recent != nil)
        if named { return n == 0 ? .numbers : n == 1 ? .reps : .all }
        return n >= 2 ? .name : .all
    }

    /// Odpowiedź na dopytanie: albo cała seria od nowa, albo tylko brakujący kawałek.
    static func answer(_ text: String, to before: String, preference: [String], recent: String?, patient: Bool = false, usual: [String: Double] = [:]) -> SetEntry? {
        let t = tokens(text)
        if numbers(t).count >= 2, Plan.match(t.map(\.norm), preference: preference) != nil { return set(text, preference: preference, recent: nil, patient: patient, usual: usual) }
        return set(before + " " + text, preference: preference, recent: recent, patient: patient, usual: usual)
    }

    static func show(_ x: Double) -> String {
        x == x.rounded() ? String(Int(x)) : String(x).replacingOccurrences(of: ".", with: ",")
    }

    // MARK: Przypomnienie

    static let ordinals = ["pierwszej": 1, "drugiej": 2, "trzeciej": 3, "czwartej": 4, "piatej": 5, "szostej": 6, "siodmej": 7, "osmej": 8, "dziewiatej": 9, "dziesiatej": 10, "jedenastej": 11, "dwunastej": 12, "trzynastej": 13, "czternastej": 14, "pietnastej": 15, "szesnastej": 16, "siedemnastej": 17, "osiemnastej": 18, "dziewietnastej": 19]

    /// „Zawibruj dwa razy": ile impulsów i reszta zdania. Nil, gdy o wibracji nie ma mowy.
    static func vibration(_ t: [Token]) -> (pulses: Int?, rest: [Token])? {
        func isBuzz(_ w: String) -> Bool { ["zawibr", "zawiruj", "wibruj", "wibrow", "wibracj"].contains { w.hasPrefix($0) } }
        guard let at = t.firstIndex(where: { isBuzz($0.norm) }) else { return nil }
        var used: Set<Int> = [at], pulses: Int?
        if at > 0, t[at - 1].norm == "za" { used.insert(at - 1) }   // „za wibruj" bywa zapisane osobno
        if let k = used.min(), k > 0, ["i", "a", "oraz", "niech"].contains(t[k - 1].norm) { used.insert(k - 1) }
        let words = ["jeden": 1, "dwa": 2, "trzy": 3, "cztery": 4, "piec": 5, "szesc": 6]
        for i in t.indices where pulses == nil {
            let w = t[i].norm
            if w == "dwukrotnie" { pulses = 2; used.insert(i) }
            else if w == "trzykrotnie" { pulses = 3; used.insert(i) }
            else if ["raz", "razy", "x"].contains(w) {
                if i > 0, let n = words[t[i - 1].norm] ?? Int(t[i - 1].norm) { pulses = n; used.insert(i - 1); used.insert(i) }
                else if w == "raz" { pulses = 1; used.insert(i) }
            }
        }
        let rest = t.indices.filter { !used.contains($0) }.map { t[$0] }
        return (pulses.map { min(6, max(1, $0)) }, Array(rest.drop { filler.contains($0.norm) }))
    }
    private static let filler: Set<String> = ["mi", "prosze", "zeby", "zebym", "aby", "abym", "by", "ze", "i", "a", "przypomniec", "przypomnij", "przypomniala", "przypomnial", "przypomnialo", "przypomnienie",
                                              "pamietac", "pamietal", "zapisz", "dodaj", "ustaw", "opaska", "opaske", "opasce", "na", "telefon"]

    static func reminder(_ text: String, now: Date, calendar: Calendar = .current) -> ReminderEntry? {
        let all = tokens(text), buzz = vibration(all)
        let (date, timed, rest) = When.find(buzz?.rest ?? all, now, calendar, loose: true)
        guard let date, timed else { return nil }
        return entry(date, rest.map(\.raw), buzz)
    }

    private static func entry(_ date: Date, _ words: [String], _ buzz: (pulses: Int?, rest: [Token])?) -> ReminderEntry {
        let skip: Set<String> = buzz == nil ? ["zeby", "zebym", "ze"] : filler
        let rest = words.drop { skip.contains(String(fold($0))) }
        return ReminderEntry(date: date, text: rest.isEmpty ? "przypomnienie" : rest.joined(separator: " "), pulses: buzz?.pulses)
    }
}

/// To, co wychodzi z telefonu do publicznego repozytorium: tylko dzień, kod ćwiczenia i dwie liczby.
/// Wynik powstaje z listy kodów i liczb, nigdy z tekstu, więc nazwy, przypomnienia i usłyszane słowa nie mają jak tu trafić.
enum Export {
    static func json(_ lines: [String], calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        let rows: [String] = lines.compactMap { line in
            let p = line.components(separatedBy: " | ")
            f.dateFormat = "yyyy-MM-dd HH:mm:ss"
            guard p.count == 4, let when = f.date(from: p[0]), let e = Plan.find(p[1]) else { return nil }
            let n = p[3].components(separatedBy: " x ")
            guard n.count == 2, let kg = Double(n[0].replacingOccurrences(of: ",", with: ".")), let reps = Int(n[1]),
                  (0...500).contains(kg), (1...50).contains(reps) else { return nil }
            f.dateFormat = "yyyy-MM-dd"
            let day = f.string(from: when.addingTimeInterval(-4 * 3600))   // dzień zmienia się o 4:00, tak jak w widżecie
            return "[\"\(day)\",\"\(e.id)\",\(kg),\(reps)]"
        }
        return "{\"sets\":[" + rows.suffix(400).joined(separator: ",") + "]}"
    }
}
