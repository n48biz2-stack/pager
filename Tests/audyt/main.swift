import Foundation
setvbuf(stdout, nil, _IOLBF, 0)
var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Warsaw")!
func t(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date { c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: mi))! }
let f = DateFormatter(); f.timeZone = c.timeZone; f.dateFormat = "EEE dd.MM HH:mm"; f.locale = Locale(identifier: "en_US_POSIX")
let now = t(2026, 12, 30, 14)   // środa 14:00
print("== PRZYPOMNIENIA, teraz " + f.string(from: now))
for s in ["o 8 rano leki", "jutro o 8 rano leki", "o 8 leki", "za 2 dni o 10 paczka", "za tydzień o 10 dentysta", "pojutrze o 10 paczka", "o 12.30 obiad", "jutro o 12.30 obiad", "o 19.45 film", "o wpół do ósmej film", "w południe obiad", "o północy test", "kwadrans po siódmej film", "4 stycznia o 10 spotkanie", "w czwartek o 10 spotkanie", "w środę o 10 spotkanie", "za 90 sekund herbata", "za godzinę i 15 minut ciasto", "za półtorej godziny ciasto", "wieczorem leki", "jutro rano leki", "o 25 cos", "za 0 minut test", "za 100000 godzin test", "o 17 30 minut spaceru", "codziennie o 17 leki", "zawibruj o 8 rano leki"] {
    let r = Parser.reminder(s, now: now, calendar: c)
    print("P|\(s)|\(r.map { f.string(from: $0.date) + " | " + $0.text } ?? "nie rozumie")")
}
print("== LISTA")
var l = Lista(items: [.init(id: "pranie", text: "Pranie"), .init(id: "farba", text: "Kupić farbę"), .init(id: "wczoraj", text: "Oddać rower", date: t(2026, 12, 29, 10), timed: true), .init(id: "dzis", text: "Zebranie", date: t(2026, 12, 30, 9), timed: true)])
for s in ["nie kupiłem farby", "nie zrobiłem prania", "jutro zrobię pranie", "muszę zrobić pranie", "usuń pranie", "zapisz o 8 telefon", "zapisz telefon jutro o 12.30", "zapisz kupić 2 kg ryżu", "zapisz faktura 10.05 zapłacić", "zapisz", "co mam jutro", "opowiedz mi o praniu", "zapisz za godzinę telefon"] {
    print("L|\(s)|\(l.said(s, now, c).map { "\($0)" } ?? "nil")")
}
print("L|zaległy termin widać? zadania \(l.tasks(now).map(\.id)), terminy \(l.dates(now, c).map(\.id))")
l.clean(t(2027, 2, 5)); print("L|po 37 dniach zostało: \(l.items.map(\.id))")
print("== TABLICA")
let b = Board(items: [.init(id: "a", name: "Kwiaty rano", icon: "", hour: 10, words: [["kwiat", "ran"], ["kwiat"]]), .init(id: "b", name: "Książka", icon: "", hour: 20, words: [["ksiazk"], ["czyta"]])])
for s in ["nie wziąłem jeszcze kwiatów", "jeszcze nie zrobiłem książki", "nie przeczytałem książki", "zaraz zrobię kwiaty", "książka zrobiona"] { print("B|\(s)|\(b.said(Parser.tokens(s).map(\.norm), now, c).map { "\($0)" } ?? "nil")") }
print("== ZGODNOŚĆ DANYCH")
let e = JSONEncoder()
var j = String(decoding: try! e.encode(l), as: UTF8.self)
func reads(_ s: String) -> Bool { (try? JSONDecoder().decode(Lista.self, from: Data(s.utf8))) != nil }
print("Z|pełny zapis czyta się: \(reads(j))")
print("Z|bez pola page: \(reads(j.replacingOccurrences(of: "\"page\":0,", with: "").replacingOccurrences(of: ",\"page\":0", with: "")))")
print("Z|bez pola timed: \(reads("{\"items\":[{\"id\":\"1\",\"text\":\"x\",\"added\":0}],\"gone\":[],\"page\":0}"))")
print("Z|obcięty zapis: \(reads(String(j.dropLast(5))))")
print("== SERIE Z WIDGETU BEZ OTWIERANIA APLIKACJI")
func sync(_ puts: [String], _ taken: [String]) -> (added: Int, taken: [String]) {   // te same dwa kroki co syncGym
    let new = puts.filter { !taken.contains($0) }
    return (new.count, new.isEmpty ? taken : Array((taken + new).suffix(100)))
}
for n in [60, 100, 130] {
    let puts = (0..<n).map { "k\($0)" }; var taken: [String] = [], total = 0, steps: [Int] = []
    for _ in 0..<3 { let r = sync(puts, taken); taken = r.taken; total += r.added; steps.append(r.added) }
    print("W|\(n) serii w widgecie, po trzech otwarciach dopisane \(total) (\(steps))")
}
var box = GymInbox(), g = Export.gym([], Gym.Spec(), taken: [], calendar: c), n = GymNow(g, box, now, c)
for i in 0..<130 { n.act("save", "", 0, now, key: "x\(i)"); box = n.box }
print("W|widget trzyma nieodebrane wpisy: \(box.puts.count)")
print("== OPASKA")
let mine: [Int: UInt32] = [2: 5000, 3: 9000], read: [Int: UInt32] = [1: 0, 2: 5000, 3: 9000, 4: 0, 5: 0, 6: 0]
print("O|pusty plan po starcie kasuje: \(BandPlan.steps(read: read, mine: mine, want: [], now: 1000).clear)")
print("O|przypomnienie 2 min od budzika: \(BandPlan.steps(read: [1: 7000, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0], mine: [:], want: [.init(at: 7120, term: false)], now: 1000).set.count) wpisanych")
print("== DZIEŃ")
let late = "2026-12-31 00:30:00 | ua1 | x | 80 x 6"
print("D|seria 0:30, widget dzień: \(Export.gym([late], Gym.Spec(), taken: [], calendar: c).rows[0].days.last!.day), odpowiedź głosem: \(Talk.plan("ile ostatnio na skosie", lines: [late], preference: ["ua"], now: t(2026, 12, 31, 1), calendar: c))")
print("== LICZBY SKRAJNE")
for s in ["skos 900 na 5", "skos 80 na 0", "skos -20 na 5", "skos 80 na 60", "skos 80", "", "80 na 6"] { print("N|\(s)|\(Parser.set(s, preference: ["ua"], recent: nil).map { "\($0.id) \($0.kg) x \($0.reps)" } ?? "odrzucone")") }
print("== WYDAJNOŚĆ")
let ids = Plan.all.map(\.id)
func lines(_ n: Int) -> [String] { (0..<n).map { i in let d = c.date(byAdding: .day, value: -(i / 25) * 2, to: now)!; let p = c.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d 12:00:00 | %@ | Nazwa | 80 x 6", p.year!, p.month!, p.day!, ids[i % 9 + (i / 25 % 4) * 9]) } }
for n in [100, 1000, 5000, 15000] {
    let x = lines(n); var s = Date(); _ = Talk.plan("ile ostatnio na skosie", lines: x, preference: ["ua"], now: now, calendar: c); let a = Date().timeIntervalSince(s)
    s = Date(); _ = Export.gym(x, Gym.Spec(), taken: [], calendar: c); let b = Date().timeIntervalSince(s)
    print(String(format: "S|%d serii: pytanie %.3f s, stan widgetu %.3f s", n, a, b))
}
