import Foundation

// Malutki model z losowymi wagami: mówi bzdury, ale przechodzi całą drogę, tę samą co Bielik w telefonie.
setvbuf(stdout, nil, _IONBF, 0)
guard let m = Llama(path: CommandLine.arguments[1]) else { print("BŁĄD: model się nie wczytał"); exit(1) }
for exact in [true, true, false] {
    guard let a = m.answer("Dane: skos 2 dni temu: 90 kg na 6. Ile ostatnio?", exact: exact) else { print("BŁĄD: brak odpowiedzi"); exit(1) }
    print("odpowiedź \(a.count) znaków, zdań po czyszczeniu: \(Talk.clean(a).count)")
}
print("MODEL DZIAŁA")
