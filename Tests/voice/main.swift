import Foundation

// Ten sam silnik i te same pliki co w telefonie, uruchomione na komputerze, który buduje aplikację.
guard let s = Speech(folder: "Libs/glos") else { print("BŁĄD: głos się nie wczytał"); exit(1) }
for text in Phrases.fixed + [Phrases.set("Rozpiętki na maszynie", kg: 141, reps: 7), Phrases.spoken("o 17:30")] {
    let t = Date()
    guard let r = s.make(text), r.seconds > 0.4, r.seconds < 8, r.wav.count > 20_000 else { print("BŁĄD: \(text)"); exit(1) }
    print(String(format: "%.1f s mowy, liczone %.1f s: ", r.seconds, Date().timeIntervalSince(t)) + text)
}
print("GŁOS DZIAŁA")
