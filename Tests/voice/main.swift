import Foundation

// Ten sam silnik i te same pliki co w telefonie. Próbka trafia do dziennika, żeby dało się sprawdzić wymowę.
setvbuf(stdout, nil, _IONBF, 0)
guard let s = Speech(folder: CommandLine.arguments[1]) else { print("BŁĄD: głos się nie wczytał"); exit(1) }
let texts = ["Na skosie? Ostatnio poszło dziewięćdziesiąt na sześć. Całkiem nieźle!", Phrases.sample[1], Phrases.all[.saved]![0]]
for (i, text) in texts.enumerated() {
    let t = Date()
    guard let r = s.make(text), r.seconds > 0.4, r.seconds < 9 else { print("BŁĄD: \(text)"); exit(1) }
    try! r.wav.write(to: URL(fileURLWithPath: "\(CommandLine.arguments[2])/proba\(i).wav"))
    print(String(format: "%.2f s mowy, liczone %.1f s: ", r.seconds, Date().timeIntervalSince(t)) + text)
}
print("GŁOS DZIAŁA")
