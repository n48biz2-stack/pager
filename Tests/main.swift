import Foundation

var bad = 0
func check<T: Equatable>(_ name: String, _ got: T, _ want: T) {
    if got != want { bad += 1; print("ŹLE  \(name): \(got), miało być \(want)") } else { print("ok   \(name)") }
}
let lower = Plan.preference(current: nil, last: "ua")          // następny po Upper A jest Lower A
func s(_ text: String, _ id: String?, _ kg: Double = 0, _ reps: Int = 0, pref: [String] = lower, recent: String? = nil) {
    check(text, Parser.set(text, preference: pref, recent: recent), id.map { SetEntry(id: $0, kg: kg, reps: reps) })
}
check("kolejność", lower, ["la", "ub", "lb", "ua"])
s("23 ciężar 65 na pięć", "ub5", 65, 5)
s("100 ciężar 200 na pięć", nil)
s("300 na pięć", "la1", 300, 5, recent: "la1")
s("300 na pięć", nil)
s("przysiad 120 na 6", "la1", 120, 6)
s("Przysiad sto dwadzieścia na pięć", "la1", 120, 5)
s("przysiad ze sztangą 122,5 kg na 5 powtórzeń", "la1", 122.5, 5)
s("wznosy bokiem dwanaście i pół na osiem", "ua5", 12.5, 8)
s("wznosy bokiem 12 i pół na 8", "ua5", 12.5, 8)
s("wyciskanie skos 90 na 6", "ua1", 90, 6)
s("wyciskanie nad głowę 65 na 5", "ub5", 65, 5)
s("OHP 65 na 5", "ub5", 65, 5)
s("triceps nad głową 50 na 11", "ua7", 50, 11)
s("triceps 24 na 8", "ub8", 24, 8, pref: ["ub", "lb", "ua", "la"])
s("tył barku 67 na 8", "ub7", 67, 8)
s("tył barku 67 na 8", "ua9", 67, 8, pref: ["ua", "la", "ub", "lb"])
s("przód szyi zero na osiemnaście", "ua10", 0, 18, pref: ["ua", "la", "ub", "lb"])
s("podchwyt 7", "ua4", 0, 7)
s("podchwyt siedem razy", "ua4", 0, 7)
s("ławka rzymska 60 na 7", "la2", 60, 7)
s("prostowanie nogi 86 na 8", "la5", 86, 8)
s("prostowanie nóg 86 na 8", "lb6", 86, 8, pref: ["lb", "ua", "la", "ub"])
s("uginanie nóg 86 na siedem", "la6", 86, 7)
s("uginanie młotkowe 17,5 na 8", "ua6", 17.5, 8)
s("uginanie nogi jednonóż siedząc 86 na 6", "lb5", 86, 6)
s("wspięcia na suwnicy 150 na 10", "lb4", 150, 10)
s("wspięcia 20 na 10", "la4", 20, 10)
s("ściąganie drążka 90 na 8", "ub2", 90, 8)
s("palce do drążka 12", "lb3", 0, 12)
s("martwy ciąg rumuński 100 na 6", "lb1", 100, 6)
s("rozpiętki 141x6", "ub3", 141, 6)
s("przysiad 120", nil)
s("przysiad", nil)
s("przysiad 1200 na 5", nil)
s("młotkowanie 100 x 5", "ua6", 100, 5)
s("młotkowanie 100×5", "ua6", 100, 5)
s("młotkowanie 100x5", "ua6", 100, 5)
s("młotkowanie sto razy pięć", "ua6", 100, 5)
s("młotkowanie sto na pięć razy", "ua6", 100, 5)
s("młotkowanie sto na pięć raz", "ua6", 100, 5)
s("młotki setka na piątkę", "ua6", 100, 5)
s("motkowanie 100 na 5", "ua6", 100, 5)
s("młot kowanie 100 na 5", "ua6", 100, 5)
s("błotkowanie 100 na 5", "ua6", 100, 5)
s("młodkowanie 100 na 5", "ua6", 100, 5)
s("wiosłowane 92,5 na 7", "ua2", 92.5, 7)
s("przysiat 120 na 5", "la1", 120, 5)
s("rospientki 141 na 7", "ub3", 141, 7)
s("samochód 120 na 5", nil)
s("no i co tam 100 na 5", nil)
s("młotkowanie 105", nil)
check("sklejone 105", Parser.set("młotkowanie 105", preference: lower, recent: nil, patient: true), SetEntry(id: "ua6", kg: 100, reps: 5))
check("85 zostaje pytaniem", Parser.set("młotkowanie 85", preference: lower, recent: nil, patient: true), nil)
func m(_ text: String, _ want: Missing) { check("brakuje: " + text, Parser.missing(text, preference: lower, recent: nil), want) }
m("młotkowanie 100", .reps)
m("młotkowanie", .numbers)
m("100 na 5", .name)
m("coś tam", .all)
func a(_ before: String, _ text: String, _ id: String?, _ kg: Double = 0, _ reps: Int = 0) {
    check("\(before) + \(text)", Parser.answer(text, to: before, preference: lower, recent: nil), id.map { SetEntry(id: $0, kg: kg, reps: reps) })
}
a("młotkowanie 100", "na pięć", "ua6", 100, 5)
a("młotkowanie 100", "5", "ua6", 100, 5)
a("100 na 5", "młotkowanie", "ua6", 100, 5)
a("młotkowanie", "100 na 5", "ua6", 100, 5)
a("młotkowanie 100", "przysiad 120 na 6", "la1", 120, 6)
a("młotkowanie 100", "nie wiem", nil)
check("podpowiedzi", Plan.hints.count <= 90, true)

func c(_ text: String, _ want: Command?, _ rest: String = "") {
    let got = Parser.command(in: text)
    check(text, got?.0, want); if want != nil { check("  reszta", got?.1, rest) }
}
c("no i mówię mu Zapisz serię przysiad 120 na 5", .set, "przysiad 120 na 5")
c("zapisz serie, skos 90 na 6", .set, "skos 90 na 6")
c("zapisz serię", .set, "")
c("zapisz serię skos 90 na 6 cofnij serię", .undo, "")
c("Pager, przypomnij mi za godzinę Żabka", .remind, "za godzinę Żabka")
c("pager przypomnij o 17 trening", .remind, "o 17 trening")
c("Pejdżer przypomnij mi jutro o 9 Galilu", .remind, "jutro o 9 Galilu")
c("Pager przypomnij", .remind, "")
c("i wtedy przypomnij mi o tym jutro o 9", nil)
c("przypomnij mi za godzinę Żabka", nil)
c("Pager przypomnij o 17 mleko no i przypomnij mi potem", .remind, "o 17 mleko no i przypomnij mi potem")
c("zwykła rozmowa o treningu", nil)

var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Warsaw")!
func d(_ day: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))! }
func r(_ text: String, _ at: Date?, _ what: String = "", now: Date = d(29, 14)) {
    check(text, Parser.reminder(text, now: now, calendar: cal), at.map { ReminderEntry(date: $0, text: what) })
}
r("za 2 godziny zadzwonić do mamy", d(29, 16), "zadzwonić do mamy")
r("za dwie godziny zadzwonić", d(29, 16), "zadzwonić")
r("za pół godziny pranie", d(29, 14, 30), "pranie")
r("za półtorej godziny pranie", d(29, 15, 30), "pranie")
r("za godzinę wyjąć mięso", d(29, 15), "wyjąć mięso")
r("za 15 minut żebym wyszedł", d(29, 14, 15), "wyszedł")
r("o 17 trening", d(29, 17), "trening")
r("o 17:05 trening", d(29, 17, 5), "trening")
r("o siedemnastej trzydzieści trening", d(29, 17, 30), "trening")
r("o dwudziestej pierwszej suplementy", d(29, 21), "suplementy")
r("o 5 trening", d(29, 17), "trening")
r("o 8 suplementy", d(30, 8), "suplementy", now: d(29, 23))
r("jutro o 9 zadzwonić do Galilu", d(30, 9), "zadzwonić do Galilu")
r("zadzwonić do mamy o 18", d(29, 18), "zadzwonić do mamy")
r("pamiętać o psie o 18", d(29, 18), "pamiętać o psie")
r("o 8 wieczorem suplementy", d(29, 20), "suplementy")
r("kupić mleko", nil)

check("liczba", Phrases.words(141), "sto czterdzieści jeden")
check("tysiące", Phrases.words(2312), "dwa tysiące trzysta dwanaście")
check("waga", Phrases.weight(52.5), "pięćdziesiąt dwa i pół")
check("waga 1,25", Phrases.weight(1.25), "jeden i ćwierć")
check("waga 22,75", Phrases.weight(22.75), "dwadzieścia dwa przecinek siedemdziesiąt pięć")
check("seria", Phrases.set("Przysiad", kg: 122.5, reps: 5), "Przysiad, sto dwadzieścia dwa i pół na pięć.")
check("bez ciężaru", Phrases.set("Tył szyi", kg: 0, reps: 25), "Tył szyi, bez ciężaru na dwadzieścia pięć.")
check("która seria", Phrases.series(3), "Seria trzecia.")
check("godzina", Phrases.spoken("jutro o 9:00"), "Jutro o dziewiątej.")
check("godzina z minutami", Phrases.spoken("o 17:05"), "O siedemnastej zero pięć.")
check("treść", Phrases.spoken("kupić 2 kiwi i 1,5 l wody"), "Kupić dwa kiwi i jeden i pół l wody.")
check("cofnięte", Phrases.spoken("Wiosłowanie, 92,5 na 7"), "Wiosłowanie, dziewięćdziesiąt dwa i pół na siedem.")
check("bez cyfr na stałe", Phrases.fixed.contains { $0.contains { $0.isNumber } }, false)
for k in Phrases.Kind.allCases where Phrases.all[k]!.count > 1 {
    var before = Phrases.pick(k)
    for _ in 0..<30 { let now = Phrases.pick(k); check("bez powtórki \(k)", now == before, false); before = now }
}

c("Pager, ile ostatnio zrobiłem na skosie?", .ask, "ile ostatnio zrobiłem na skosie")
c("Pejdżer co myślisz o ostatniej serii", .ask, "co myślisz o ostatniej serii")
c("Pager", .ask, "")
c("Pager zapisz serię przysiad 120 na 5", .set, "przysiad 120 na 5")

let log = ["2026-12-30 18:00:00 | la1 | Przysiad | 120 x 5", "2026-12-30 18:05:00 | la1 | Przysiad | 120 x 6", "2027-01-04 18:00:00 | ua1 | Wyciskanie na skosie | 92,5 x 5"]
func plan(_ q: String, _ day: Date) -> String {
    switch Talk.plan(q, lines: log, preference: ["ua", "la", "ub", "lb"], now: day, calendar: cal) {
    case .say(let s): return Phrases.spoken(s)
    case .model(let p): return "ROZMOWA" + (p.contains(q) ? "" : " BRAK PYTANIA")
    }
}
let later = cal.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 12))!
check("skos", plan("ile było ostatnio na skosie", d(31, 10)), "Dziewięćdziesiąt na sześć, trzy dni temu.")
check("skos postęp", plan("czy na skosie idę do przodu", later), "Tak, o dwa i pół kg.")
check("skos jeden raz", plan("czy na skosie idę do przodu", d(31, 10)), "Mam dopiero jeden trening, dziewięćdziesiąt na sześć.")
check("rekord", plan("jaki mam rekord na skosie", later), "Dziewięćdziesiąt dwa i pół na pięć.")
check("kiedy", plan("kiedy robiłem przysiad", d(31, 10)), "Wczoraj, sto dwadzieścia na sześć.")
check("przysiad", plan("ile zrobiłem dziś w przysiadzie", d(30, 20)), "Sto dwadzieścia na sześć, dziś.")
check("brak danych", plan("ile ostatnio w martwym ciągu", d(30, 20)), "Martwy ciąg? Nie mam jeszcze żadnej serii.")
check("dziś", plan("ile dziś zrobiłem serii", d(30, 20)), "Przysiad, sto dwadzieścia na sześć.")
check("rozmowa", plan("nie chce mi się", d(30, 20)), "ROZMOWA")
// Tablica dnia na zmyślonej liście.
let board = Board(items: [.init(id: "a", name: "Kwiaty", icon: "", hour: 8, words: [["kwiat"]]), .init(id: "b", name: "Okna rano", icon: "", hour: 10, words: [["okn", "ran"], ["okn"]]),
                          .init(id: "c", name: "Okna wieczór", icon: "", hour: 20, words: [["okn", "wiecz"], ["okn"]]), .init(id: "d", name: "Gitara", icon: "", hour: 20, words: [["gitar"], ["gral"]])])
func said(_ t: String, _ day: Date) -> Board.Said? { board.said(Parser.tokens(t).map(\.norm), day, cal) }
check("tablica wieczór", said("okna zrobione", d(30, 20)), .mark(["c"], true))
check("tablica rano", said("okna zrobione", d(30, 9)), .mark(["b"], true))
check("tablica wprost", said("okna rano zrobione", d(30, 21)), .mark(["b"], true))
check("tablica po północy", said("odhacz okna", d(31, 1)), .mark(["c"], true))
check("tablica dwie", said("gitara i okna zrobione", d(30, 20)).map { "\($0)" }, "mark([\"c\", \"d\"], true)")
check("tablica cofnij", said("cofnij gitarę", d(30, 20)), .mark(["d"], false))
check("tablica wszystko", said("wszystko zrobione", d(30, 12)), .mark(["a", "b"], true))
check("tablica zostało", said("co mi zostało", d(30, 12)), .left)
check("tablica nie seria", said("ile zrobiłem na skosie", d(30, 12)), nil)
check("tablica nie rozmowa", said("lubię kwiaty", d(30, 12)), nil)
var ticked = board
ticked.mark(["a", "b"], true, d(29, 12), cal); ticked.mark(["a"], true, d(30, 12), cal)
check("tablica seria dni", ticked.streak("a", d(30, 12), cal), 2)
check("tablica seria z wczoraj", ticked.streak("b", d(30, 12), cal), 1)
check("tablica odpowiedź", Phrases.spoken(ticked.answer(.mark(["a"], true), d(30, 12), cal)), "Jest, kwiaty. Jedna z czterech.")
check("tablica następna", ticked.next(d(30, 12), cal)?.item.id, "b")
var moved = board
check("historia", moved.merge(["2026-12-28": ["a", "?"], "2026-12-30": ["a", "b", "c", "d"]], d(30, 12), cal), true)
check("historia nie dziś", moved.done(d(30, 12), cal), [])
check("historia kratki", moved.past(3, d(30, 12), cal), [0.5, 0, 0])
check("historia drugi raz", moved.merge(["2026-12-28": ["b"]], d(30, 12), cal), false)
// Widget Trening
let spec = Gym.Spec(plan: ["la1": [3, 5, 7], "la2": [2, 5, 7]], start: ["la1": [120, 5], "la2": [60, nil]])
let lines0 = ["2026-12-30 18:00:00 | la1 | Przysiad | 120 x 8", "2026-12-30 18:05:00 | la1 | Przysiad | 122,5 x 5"]
var gg = GymNow(Export.gym([], spec, taken: [], calendar: cal), GymInbox(), d(30, 12), cal)
check("trening następny", gg.workout, "la")
check("trening start", gg.value, Num(kg: 120, reps: 6))
gg.act("kg", "", 2.5, d(30, 12), key: "x"); gg.act("save", "", 0, d(30, 12), key: "k1")
check("trening wpis", gg.box.puts.map(\.num), [Num(kg: 122.5, reps: 6)])
check("trening zostaje", gg.row?.id, "la1")
gg.act("save", "", 0, d(30, 12), key: "k2"); gg.act("save", "", 0, d(30, 12), key: "k3")
check("trening dalej", gg.row?.id, "la2")
let again = GymNow(Export.gym([], spec, taken: [], calendar: cal), gg.box, d(30, 13), cal)
check("trening po odczycie", again.done(again.list[0])?.count, 3)
let twice = GymNow(Export.gym(["2026-12-30 12:00:00 | la1 | Przysiad | 122,5 x 6"], spec, taken: ["k1"], calendar: cal), gg.box, d(30, 13), cal)
check("trening bez podwójnych", twice.done(twice.list[0])?.count, 3)
let after = GymNow(Export.gym(lines0, spec, taken: [], calendar: cal), GymInbox(), d(31, 12), cal)
check("trening kolejny dzień", after.workout, "ub")
check("trening cel w górę", Gym.goal(after.gym.rows.first { $0.id == "la1" }!, "2027-01-03"), Num(kg: 125, reps: 6))
check("trening cel powtórzenie", Gym.goal(after.gym.rows.first { $0.id == "ua1" }!, "2027-01-03"), Num(kg: 90, reps: 7))
check("liczba kg", [Gym.show(122.5), Gym.show(100), Gym.show(0), Gym.show(1.25)], ["122,5", "100", "0", "1,25"])
// Lista i terminy. 30.12.2026 to środa.
func dt(_ y: Int, _ m: Int, _ dd: Int, _ h: Int = 0, _ mi: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: dd, hour: h, minute: mi))! }
var li = Lista(items: [.init(id: "1", text: "Zmienić opony", added: dt(2026, 12, 1)), .init(id: "2", text: "Kupić farbę", added: dt(2026, 12, 2)), .init(id: "3", text: "Wizyta u fryzjera", date: dt(2027, 1, 4, 10), timed: true),
                       .init(id: "4", text: "Kupić żarówki", added: dt(2026, 12, 3))])
func ls(_ s: String) -> Lista.Said? { li.said(s, d(30, 12), cal) }
check("lista termin", ls("zapisz rozmowę o kredycie w poniedziałek o 10"), .add("Rozmowę o kredycie", dt(2027, 1, 4, 10), true))
check("lista zwykłe", ls("zapisz mi kupić ryż i mleko"), .add("Kupić ryż i mleko", nil, false))
check("lista data", ls("dodaj dentysta 23 marca o 13:30"), .add("Dentysta", dt(2027, 3, 23, 13, 30), true))
check("lista słownie", ls("zapisz na listę oddać rower czwartego stycznia"), .add("Oddać rower", dt(2027, 1, 4), false))
check("lista jutro", ls("zapisz paczka jutro"), .add("Paczka", dt(2026, 12, 31), false))
check("lista tydzień", ls("zanotuj przegląd za dwa tygodnie"), .add("Przegląd", dt(2027, 1, 13), false))
check("lista po południu", ls("zapisz kawa z Tomkiem w piątek o piątej"), .add("Kawa z Tomkiem", dt(2027, 1, 1, 17), true))
check("lista sama godzina", ls("zapisz telefon do banku o 9"), .add("Telefon do banku", dt(2026, 12, 31, 9), true))
check("lista zrobione", ls("opony zrobione"), .done("1"))
check("lista odmiana", ls("odhacz farba"), .done("2"))
check("lista usuń", ls("usuń wizytę u fryzjera"), .drop("3"))
check("lista która", ls("kupić zrobione"), .which)
check("lista pytanie", ls("co mam do zrobienia"), .tasks)
check("lista terminy", ls("jakie mam terminy"), .dates(nil))
check("lista dzień", ls("co mam w poniedziałek"), .dates(dt(2027, 1, 4)))
check("lista nie seria", ls("ile zrobiłem na skosie"), nil)
check("lista nie rozmowa", ls("nie chce mi się dzisiaj"), nil)
check("lista odpowiedź", Phrases.spoken(li.answer(.add("Dentysta", dt(2027, 3, 23, 13, 30), true), d(30, 12), cal)), "Zapisane. Dentysta, dwudziestego trzeciego marca o trzynastej trzydzieści.")
check("lista odpowiedź dzień", Phrases.spoken(li.answer(.dates(nil), d(30, 12), cal)), "Wizyta u fryzjera, w poniedziałek o dziesiątej.")
check("lista odpowiedź zadania", li.answer(.tasks, d(30, 12), cal), "Masz trzy zadania. Kupić żarówki, Kupić farbę, Zmienić opony.")
li.toggle("1", d(30, 12))
check("lista cofnij", ls("cofnij opony"), .undo("1"))
check("lista znika", [li.tasks(d(30, 12)).count, li.tasks(d(30, 13)).count], [3, 2])
li.remove("2")
check("lista nie wraca", li.merge([.init(id: "2", text: "Kupić farbę"), .init(id: "9", text: "Nowe")]).map(\.id), ["9"])
// Opaska: ramki opublikowane w wearable5.0 i whoopv5.
func hex(_ d: Data) -> String { d.map { String(format: "%02X", $0) }.joined() }
check("opaska przywitanie", hex(BandWire.hello(1)), "AA0108000001E67123019101363E5C8D")
check("opaska wibracja", hex(BandWire.frame(19, 2, [1, 47, 152, 0, 0, 0, 0, 0, 0, 0, 0, 0])), "AA0114000001E1E1230213012F9800000000000000000000E1A1FEB4")
check("opaska długość", BandWire.buzz(.long, 3).count, 28)
var ev: [UInt8] = [0xAA, 1, 16, 0, 1, 0]
let evc = BandWire.crc16(ev)
ev += [UInt8(evc & 255), UInt8(evc >> 8), 48, 5, 14, 0, 1, 2, 0, 0, 0, 0, 0, 0, 9, 9, 9, 9]
check("opaska stuknięcie", BandWire.tap(Data(ev)), 513)
ev[10] = 9
check("opaska inne zdarzenie", BandWire.tap(Data(ev)), nil)
check("opaska przerwa", [BandWire.rest("3–4 min"), BandWire.rest("90 s"), BandWire.rest("")], [180, 90, nil])
check("trening start", Gym.mode(["zaczynam", "trening"]), true)
check("trening koniec", Gym.mode(["koniec", "treningu"]), false)
check("trening pytanie", Gym.mode(["kiedy", "zaczynam", "trening"]), nil)
check("trening inne", Gym.mode(["zapisz", "trening", "w", "piatek"]), nil)
var full = GymNow(Export.gym([], spec, taken: [], calendar: cal), GymInbox(), d(30, 12), cal)
var rounds = 0
while !full.finished, rounds < 200 { rounds += 1; full.act("save", "", 0, d(30, 12), key: "r\(rounds)") }
check("trening stukaniem do końca", rounds, full.list.map(\.sets).reduce(0, +))
// Alarmy w opasce: ramki z testów whoop-ble-swift.
func raw(_ h: String) -> Data { Data(stride(from: 0, to: h.count, by: 2).map { i in UInt8(h.dropFirst(i).prefix(2), radix: 16)! }) }
let af = hex(BandPlan.frame(1, 1_700_000_000, [47, 152], 7, 9))
check("alarm nagłówek", String(af.prefix(16)), "AA011C000001E381")
check("alarm treść", String(af.dropFirst(22).prefix(42)), "040100F1536500002F980000000000000000071E00")
let rep = BandPlan.reply(raw("aa01200001002f81245b432a01040100f1536500002f980000000000000000071e000000c41e0ca6"))
check("alarm odpowiedź", [rep.map { Int($0.command) }, rep.map { Int($0.seq) }, rep.map { Int($0.result) }, rep.flatMap { BandPlan.time($0.body) }.map { Int($0.at) }], [67, 42, 1, 1_700_000_000])
check("alarm zdarzenie", BandWire.tap(raw("aa0110000100208130000e0000f1536500000000d173f468")), 1_700_000_000)
func w(_ t: UInt32, _ term: Bool = false) -> BandPlan.Want { .init(at: t, term: term) }
let empty = Dictionary(uniqueKeysWithValues: (1...6).map { ($0, UInt32(0)) })
var bp = BandPlan.steps(read: empty, mine: [:], want: [w(9000), w(5000, true)], now: 1000)
check("plan pierwszy raz", bp, .init(set: [2: w(5000, true), 3: w(9000)], clear: [], mine: [2: 5000, 3: 9000]))
bp = BandPlan.steps(read: empty.merging([2: 5000, 3: 9000]) { $1 }, mine: [2: 5000, 3: 9000], want: [w(5000), w(9000)], now: 1000)
check("plan bez zmian", bp, .init(set: [:], clear: [], mine: [2: 5000, 3: 9000]))
bp = BandPlan.steps(read: empty.merging([2: 5000, 3: 9000]) { $1 }, mine: [2: 5000, 3: 9000], want: [w(9000)], now: 1000)
check("plan po odhaczeniu", bp, .init(set: [:], clear: [2], mine: [3: 9000]))
bp = BandPlan.steps(read: empty.merging([1: 7000, 4: 8000]) { $1 }, mine: [1: 7000], want: [w(2000), w(3000), w(4000), w(5000), w(6000), w(7100), w(9000)], now: 1000)
check("plan nie rusza cudzych", [bp.set.keys.sorted(), bp.clear], [[2, 3, 5, 6], []])
bp = BandPlan.steps(read: empty.merging([1: 7000]) { $1 }, mine: [:], want: [w(7100), w(7200)], now: 1000)
check("plan przy budziku", bp.set.values.map(\.at), [7200])
bp = BandPlan.steps(read: empty, mine: [2: 5000], want: [w(5000), w(5030)], now: 1000)
check("plan po skasowaniu", bp.set, [2: w(5000)])
let dl = board.daily(d(30, 12), days: 2, cal) { $0.hour >= 10 }
check("codzienne godziny", dl.map(\.at), [d(30, 20), d(31, 10), d(31, 20)])
check("codzienne razem", dl[0].names, ["Okna wieczór", "Gitara"])
var bd = board; bd.mark(["c", "d"], true, d(30, 12), cal)
check("codzienne po odhaczeniu", bd.daily(d(30, 12), days: 1, cal) { $0.hour >= 10 }.count, 0)
// „Zawibruj raz albo dwa razy o godzinie, żeby mi przypomnieć o". 30.12.2026 to środa, 12:00.
func vb(_ text: String, _ at: Date?, _ what: String = "", _ n: Int? = nil) {
    check(text, Parser.reminder(text, now: d(30, 12), calendar: cal), at.map { ReminderEntry(date: $0, text: what, pulses: n) })
}
vb("zawibruj dwa razy o 17 żeby mi przypomnieć o praniu", d(30, 17), "o praniu", 2)
vb("zawibruj raz o siedemnastej żeby mi przypomnieć o praniu", d(30, 17), "o praniu", 1)
vb("Zawibruj mi 3 razy jutro o 9:30, żeby przypomnieć mi o paczce.", d(31, 9, 30), "o paczce", 3)
vb("za wibruj dwa razy za 20 minut żeby wyjąć ciasto", d(30, 12, 20), "wyjąć ciasto", 2)
vb("zawibruj w piątek o 15 dwa razy, dentysta", dt(2027, 1, 1, 15), "dentysta", 2)
vb("zawibruj o 18 kurier", d(30, 18), "kurier", nil)
vb("o 17 o praniu i zawibruj dwa razy", d(30, 17), "o praniu", 2)
vb("zawibruj jeden raz o 17", d(30, 17), "przypomnienie", 1)
vb("zawibruj dwa razy", nil)
vb("w piątek o 15 dentysta", dt(2027, 1, 1, 15), "dentysta")
check("wibracja od razu", Parser.vibration(Parser.tokens("zawibruj dwa razy")).map { [$0.pulses ?? 0, $0.rest.count] }, [2, 0])
check("wibracja brak", Parser.vibration(Parser.tokens("co mam jutro")) == nil, true)
check("wzór raz", BandPlan.pattern(1).effects, [47])
check("wzór trzy", BandPlan.pattern(3).effects, [47, 152, 47, 152, 47])
check("wzór pięć", [BandPlan.pattern(5).again], [4])
check("wzór długość", BandPlan.now(4, 1).count, BandWire.buzz(.double, 1).count)
check("wibracja przez imię", Parser.command(in: "Pager, zawibruj dwa razy o 17 i przypomnij mi o praniu").map { [$0.0.rawValue, $0.1] }, ["pager", "zawibruj dwa razy o 17 i przypomnij mi o praniu"])
vb("zawibruj dwa razy o 17 i przypomnij mi o praniu", d(30, 17), "o praniu", 2)
// Powtarzane. 30.12.2026 to środa.
func rp(_ s: String, _ days: [Int]?, _ minutes: [Int] = [], _ text: String = "", _ n: Int? = nil, strange: Bool = false) {
    check(s, Repeat.parse(s, d(30, 12), cal), days.map { RepeatEntry(days: $0, minutes: minutes, text: text, pulses: n, strange: strange) })
}
rp("przypominaj mi codziennie o 17 o spacerze", Repeat.all, [1020], "o spacerze")
rp("codziennie o 8 rano woda", Repeat.all, [480], "woda")
rp("codziennie o 5 rano woda", Repeat.all, [300], "woda")
rp("codziennie o 8 wieczorem woda", Repeat.all, [1200], "woda")
rp("codziennie o 10 i o 20 woda", Repeat.all, [600, 1200], "woda")
rp("codziennie o 10 i 20 woda", Repeat.all, [600, 1200], "woda")
rp("codziennie o 8 rano i o 8 wieczorem woda", Repeat.all, [480, 1200], "woda")
rp("codziennie o 19.45 woda", Repeat.all, [1185], "woda")
rp("codziennie o siódmej trzydzieści woda", Repeat.all, [450], "woda")
rp("każdego dnia o 21 czytanie", Repeat.all, [1260], "czytanie")
rp("w dni robocze o 9 poczta", Repeat.work, [540], "poczta")
rp("w weekendy o 11 rower", [1, 7], [660], "rower")
rp("w poniedziałki i czwartki o 9 śmieci", [2, 5], [540], "śmieci")
rp("co piątek o 15 raport", [6], [900], "raport")
rp("w każdą środę i sobotę o 18 basen", [4, 7], [1080], "basen")
rp("co tydzień w piątek o 15 raport", [6], [900], "raport")
rp("w niedziele o 10 bieganie", [1], [600], "bieganie")
rp("w niedzielę o 10 bieganie", nil)
rp("w piątek o 15 raport", nil)
rp("jutro o 9 raport", nil)
rp("zawibruj dwa razy codziennie o 17 żeby przypomnieć o wodzie", Repeat.all, [1020], "o wodzie", 2)
rp("zapisz codziennie o 17 woda", Repeat.all, [1020], "woda")
rp("codziennie woda", Repeat.all, [], "woda")
check("powtarzane nieobsługiwane", Repeat.parse("co drugi dzień o 17 woda", d(30, 12), cal)?.strange, true)
check("powtarzane co godzinę", Repeat.parse("co 2 godziny woda", d(30, 12), cal)?.strange, true)
check("następny dziś", Repeat.next(Repeat.all, 1020, after: d(30, 12), cal), d(30, 17))
check("następny jutro", Repeat.next(Repeat.all, 1020, after: d(30, 17), cal), d(31, 17))
check("następny piątek", Repeat.next([6], 900, after: d(30, 12), cal), dt(2027, 1, 1, 15))
check("następny za tydzień", Repeat.next([4], 600, after: d(30, 12), cal), dt(2027, 1, 6, 10))
check("najbliższe trzy dni", Repeat.upcoming(Repeat.all, 1020, d(30, 12), cal).count, 3)
check("najbliższy odległy", Repeat.upcoming([3], 600, d(30, 12), cal), [dt(2027, 1, 5, 10)])
check("zmiana czasu", Repeat.next(Repeat.all, 1020, after: dt(2027, 3, 27, 18), cal), dt(2027, 3, 28, 17))
check("opis dni", [Repeat.label(Repeat.all), Repeat.label([2, 5]), Repeat.label([1, 3])], ["codziennie", "w poniedziałki i czwartki", "we wtorki i niedziele"])
check("mówione", Phrases.spoken(Repeat.say(Repeat.all, [600, 1200])), "Codziennie o dziesiątej i o dwudziestej.")
check("czyszczenie", Talk.clean("Na skosie idziesz do przodu o 2,5 kg (90 - 87,5 = 2,5 kg)."), ["Na skosie idziesz do przodu o 2,5 kilo."])
check("dwa zdania", Talk.clean("**Dasz radę!** Zrób jeszcze jedną. A potem odpocznij. I"), ["Dasz radę!", "Zrób jeszcze jedną."])
check("uczciwe", Talk.honest("Na skosie idziesz do przodu o 2,5 kilo.", facts: "Skos 8 dni temu: 90 kg na 6. Skos wczoraj: 92,5 kg na 5."), true)
check("zmyślone", Talk.honest("Ostatnio 95 kilo.", facts: "Skos wczoraj: 92,5 kg na 5."), false)

check("wysyłka: tylko serie", Export.json([
    "2026-12-29 17:59:05 23 ciężar 65 na pięć",
    "2026-12-29 18:20:00 | ? | zadzwoń do mamy 500 600",
    "2026-12-29 18:21:00 | la1 | TAJNE słowa | 122,5 x 5",
    "2026-12-30 01:30:00 | la1 | Przysiad | 120 x 6",
    "2026-12-29 18:22:00 | mama | Przysiad | 120 x 6",
    "2026-12-29 18:23:00 | la1 | Przysiad | sekret x 6",
    "PRZYPOMNIENIE o 17:00: lekarz | la1 | x | 1 x 1",
], calendar: cal), "{\"sets\":[[\"2026-12-29\",\"la1\",122.5,5],[\"2026-12-29\",\"la1\",120.0,6]]}")

print(bad == 0 ? "WSZYSTKO DOBRZE" : "BŁĘDÓW: \(bad)")
exit(bad == 0 ? 0 : 1)
