import AppKit
import SwiftUI

// Obraz widgetu z przykładową listą, żeby obejrzeć układ przed wgraniem.
setvbuf(stdout, nil, _IONBF, 0)
var b = Board(items: [.init(id: "a", name: "Pierwsza rzecz dnia", icon: "figure.walk", hour: 8, words: []), .init(id: "b", name: "Druga rano", icon: "cup.and.saucer", hour: 10, words: []),
                      .init(id: "c", name: "Trzecia wieczór", icon: "moon", hour: 20, words: []), .init(id: "d", name: "Czwarta", icon: "book", hour: 20, words: [])])
let now = Calendar.current.date(bySettingHour: 20, minute: 15, second: 0, of: Date())!
b.mark(["a", "b"], true, now.addingTimeInterval(-86400)); b.mark(["a", "b"], true, now)
var gym = Gym(rows: (1...11).map { Gym.Row(id: "la\($0)", name: "Ćwiczenie numer \($0)", sets: 3, lo: 5, hi: 7) })
for i in 1...11 { gym.add("la\(i)", Num(kg: 100 + Double(i) * 2.5, reps: 6), Board.day(now.addingTimeInterval(-86400 * 3))) }
gym.add("la1", Num(kg: 105, reps: 6), Board.day(now)); gym.add("la1", Num(kg: 105, reps: 6), Board.day(now)); gym.add("la1", Num(kg: 105, reps: 5), Board.day(now)); gym.add("la2", Num(kg: 107.5, reps: 6), Board.day(now))
_ = NSApplication.shared   // bez tego rysowanie tekstu przerywa program
MainActor.assumeIsolated {
    for (n, size, w, h) in [("0", BoardView<AnyView>.Size.medium, 364.0, 170.0), ("1", .large, 364.0, 382.0)] {
        let v = BoardView(board: b, now: now, size: size, trouble: nil) { _, _, l in l }.padding(16).frame(width: w, height: h).background(Color(white: 0.12))
        let r = ImageRenderer(content: v); r.scale = 2
        let rep = NSBitmapImageRep(cgImage: r.cgImage!)
        print("WIDOK\(n) " + rep.representation(using: .png, properties: [:])!.base64EncodedString())
    }
    let info = Dictionary(uniqueKeysWithValues: gym.rows.map { ($0.id, Gym.Info(name: "Przykładowe ćwiczenie na maszynie", rir: "2/1/0", rest: "3–4 min", tempo: "20X0", note: "Uwaga", how: "Stopy lekko na zewnątrz, brzuch napięty. Zejdź nisko, kolana w linii stóp, i wstań całą stopą.")) })
    let pic: (String, Bool) -> AnyView? = { id, end in NSImage(contentsOfFile: "Widget/Zdjecia/\(id == "la2" ? "la1" : id)_\(end ? 1 : 0).jpg").map { AnyView(Image(nsImage: $0).resizable().scaledToFill()) } }
    var box = GymInbox(); box.day = Board.day(now); box.list = true
    @MainActor func out(_ n: String, _ v: some View, _ h: Double) {
        let r = ImageRenderer(content: v.padding(16).frame(width: 364, height: h).background(Color(white: 0.12))); r.scale = 2
        print("WIDOK\(n) " + NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!.base64EncodedString())
    }
    out("2", GymView(g: GymNow(gym, GymInbox(), now), size: .medium, info: info, photo: pic) { _, l in l }, 170)
    out("3", GymView(g: GymNow(gym, GymInbox(), now), size: .large, info: info, photo: pic) { _, l in l }, 382)
    out("4", GymView(g: GymNow(gym, box, now), size: .large, info: info, photo: pic) { _, l in l }, 382)
    out("5", GymView(g: GymNow(gym, GymInbox(), now), size: .tall, info: info, photo: pic) { _, l in l }, 590)
    let li = Lista(items: [.init(id: "0", text: "Oddać książkę", date: now.addingTimeInterval(-86400), timed: true), .init(id: "1", text: "Zmienić opony"), .init(id: "2", text: "Kupić farbę do pokoju"), .init(id: "3", text: "Oddać rower"), .init(id: "4", text: "Znaleźć hydraulika na czwartek"), .init(id: "5", text: "Wizyta", date: now.addingTimeInterval(86400 * 4), timed: true),
                           .init(id: "6", text: "Przegląd auta", date: now.addingTimeInterval(86400 * 25)), .init(id: "7", text: "Spotkanie", date: now.addingTimeInterval(3600), timed: true)])
    out("6", ListaView(l: li, now: now, large: false) { _, _, l in l }, 170)
    out("7", ListaView(l: li, now: now, large: true) { _, _, l in l }, 382)
}
