import AppKit
import SwiftUI

// Obraz widgetu z przykładową listą, żeby obejrzeć układ przed wgraniem.
setvbuf(stdout, nil, _IONBF, 0)
var b = Board(items: [.init(id: "a", name: "Pierwsza rzecz dnia", icon: "figure.walk", hour: 8, words: []), .init(id: "b", name: "Druga rano", icon: "cup.and.saucer", hour: 10, words: []),
                      .init(id: "c", name: "Trzecia wieczór", icon: "moon", hour: 20, words: []), .init(id: "d", name: "Czwarta", icon: "book", hour: 20, words: [])])
let now = Calendar.current.date(bySettingHour: 20, minute: 15, second: 0, of: Date())!
b.mark(["a", "b"], true, now.addingTimeInterval(-86400)); b.mark(["a", "b"], true, now)
_ = NSApplication.shared   // bez tego rysowanie tekstu przerywa program
MainActor.assumeIsolated {
    for (n, size, w, h) in [("0", BoardView<AnyView>.Size.medium, 364.0, 170.0), ("1", .large, 364.0, 382.0)] {
        let v = BoardView(board: b, now: now, size: size, trouble: nil) { _, _, l in l }.padding(16).frame(width: w, height: h).background(Color(white: 0.12))
        let r = ImageRenderer(content: v); r.scale = 2
        let rep = NSBitmapImageRep(cgImage: r.cgImage!)
        print("WIDOK\(n) " + rep.representation(using: .png, properties: [:])!.base64EncodedString())
    }
}
