import SwiftUI

/// Wygląd Tablicy: wszystko w bieli o różnej mocy, bo przezroczysty ekran początkowy zostawia tylko moc, a kolory gubi. Ten sam w widgecie i w teście obrazu.
struct BoardView<Tap: View>: View {
    enum Size { case medium, large }
    let board: Board, now: Date, size: Size, trouble: String?
    @ViewBuilder let tap: (_ item: Board.Item, _ on: Bool, _ label: AnyView) -> Tap

    static var ground: Color { Color(white: 0.12) }
    private let ink = Color.white, gray = Color.white.opacity(0.6)

    var body: some View {
        let done = board.done(now), next = board.next(now)
        if board.items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(trouble == nil ? "Tablica jest pusta" : "Brak połączenia z Pagerem").font(.system(size: 17, weight: .bold)).foregroundStyle(ink)
                Text(trouble ?? "Otwórz raz Pagera").font(.system(size: 13)).foregroundStyle(gray)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if size == .large {
                    HStack(alignment: .firstTextBaseline) {
                        Text(next == nil ? "Komplet" : next!.item.name).font(.system(size: 20, weight: .bold)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 8)
                        Text("\(done.count) z \(board.items.count)").font(.system(size: 15)).foregroundStyle(gray)
                    }
                    Text(next == nil ? "Dzisiaj" : next!.due ? "Teraz, od \(next!.item.hour):00" : "Następne o \(next!.item.hour):00")
                        .font(.system(size: 15)).foregroundStyle(gray).padding(.top, 2)
                    Spacer(minLength: 8)
                    Text("Ostatnie 14 dni").font(.system(size: 13)).foregroundStyle(gray)
                    HStack(spacing: 5) {
                        ForEach(Array(board.past(14, now).enumerated()), id: \.offset) { i, v in
                            RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.12 + 0.78 * v)).aspectRatio(1, contentMode: .fit)
                                .overlay { if i == 13 { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.white, lineWidth: 2) } }
                        }
                    }.padding(.top, 5)
                    Spacer(minLength: 8)
                }
                VStack(spacing: size == .large ? 8 : 0) {
                    ForEach(board.items) { i in
                        let on = done.contains(i.id), current = next.map { $0.due && $0.item.id == i.id } ?? false
                        tap(i, !on, AnyView(row(i, on, current)))
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func row(_ i: Board.Item, _ on: Bool, _ current: Bool) -> some View {
        let n = board.streak(i.id, now), big = size == .large
        return HStack(spacing: 12) {
            Image(systemName: i.icon).font(.system(size: 17)).frame(width: 24)
            Text(i.name).font(.system(size: big ? 15 : 13, weight: current ? .bold : .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if n > 0 { Text(n == 1 ? "1 dzień" : "\(n) dni").font(.system(size: 13)).opacity(0.7) }
            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 20, weight: .semibold))
        }
        .foregroundStyle(on ? gray : ink)
        .padding(.horizontal, big ? 12 : 4)
        .frame(maxWidth: .infinity)
        .frame(height: big ? 48 : 32)
        .background { if big { RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(on ? 0.06 : 0.14)) } }
        .overlay { if big, current { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.8), lineWidth: 2) } }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(on ? "zrobione" : "do zrobienia")
    }
}
