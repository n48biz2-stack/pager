import Foundation
setvbuf(stdout, nil, _IONBF, 0)

// Ten sam silnik i te same pliki co w telefonie.
guard let s = Speech(folder: CommandLine.arguments.last!) else { print("BŁĄD: głos się nie wczytał"); exit(1) }
for text in [Phrases.all[.saved]![0], Phrases.set("Rozpiętki na maszynie", kg: 141, reps: 7), Phrases.spoken("o 17:30")] {
    let t = Date()
    guard let r = s.make(text), r.seconds > 0.4, r.seconds < 8, r.wav.count > 20_000 else { print("BŁĄD: \(text)"); exit(1) }
    print(String(format: "%.1f s mowy, liczone %.1f s: ", r.seconds, Date().timeIntervalSince(t)) + text)
}
print("GŁOS DZIAŁA")
