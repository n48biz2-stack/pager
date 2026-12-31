import SwiftUI

/// Widget Lista: po lewej rzeczy do zrobienia, po prawej terminy, tak jak w dawnym „Ostatnio dodane".
struct ListaView<Tap: View>: View {
    let l: Lista, now: Date, large: Bool
    @ViewBuilder let tap: (_ kind: String, _ id: String, _ label: AnyView) -> Tap
    private let ink = Color.white, gray = Color.white.opacity(0.6)
    private var size: Int { large ? 7 : 3 }

    var body: some View {
        let all = l.tasks(now), pages = l.pages(now, size), page = l.page % pages, list = Array(all.dropFirst(page * size).prefix(size)), n = l.open().count
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(n == 0 ? "Brak zadań" : "\(n) " + Lista.count(n).split(separator: " ").last!).font(.system(size: 15, weight: .semibold)).foregroundStyle(ink)
                    Spacer(minLength: 0)
                    if pages > 1 {
                        Text("\(page + 1)/\(pages)").font(.system(size: 12)).foregroundStyle(gray)
                        tap("page", "", AnyView(Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(ink).frame(width: 32, height: 28).contentShape(Rectangle())))
                    }
                }.frame(height: 30)
                ForEach(list) { i in tap("toggle", i.id, AnyView(row(i))) }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity)
            Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1)
            VStack(alignment: .leading, spacing: large ? 14 : 10) {
                if large { Text("Ważne daty").font(.system(size: 15, weight: .semibold)).foregroundStyle(gray).frame(height: 30) }
                let d = l.dates(now)
                if d.isEmpty { Text("Brak terminów").font(.system(size: 15)).foregroundStyle(gray) }
                ForEach(d.prefix(large ? 5 : 2)) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.text).font(.system(size: 15, weight: .semibold)).foregroundStyle(ink).lineLimit(2).minimumScaleFactor(0.8)
                        Text(when(i)).font(.system(size: 13)).foregroundStyle(gray).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 0)
            }.frame(width: 118, alignment: .leading).padding(.top, large ? 0 : 4)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func when(_ i: Lista.Item) -> String {
        let c = Calendar.current, p = c.dateComponents([.day, .month, .hour, .minute], from: i.date!)
        let n = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: i.date!)).day!
        let day = n == -1 ? "wczoraj" : n == 0 ? "dziś" : n == 1 ? "jutro" : "\(p.day!) " + ["sty", "lut", "mar", "kwi", "maj", "cze", "lip", "sie", "wrz", "paź", "lis", "gru"][p.month! - 1]
        return day + (i.timed ? String(format: ", %d:%02d", p.hour!, p.minute!) : n > 1 ? ", za \(n) dni" : "")
    }

    private func row(_ i: Lista.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: i.done == nil ? "circle" : "checkmark.circle.fill").font(.system(size: 19, weight: .semibold))
            VStack(alignment: .leading, spacing: 0) {
                Text(i.text).font(.system(size: 14, weight: .semibold)).lineLimit(large && i.date == nil ? 2 : 1).minimumScaleFactor(0.75)
                if i.date != nil { Text("zaległe, " + when(i)).font(.system(size: 11)).foregroundStyle(gray).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }.foregroundStyle(i.done == nil ? ink : gray).frame(height: large ? 44 : 35).contentShape(Rectangle())
            .accessibilityElement(children: .combine).accessibilityValue(i.done == nil ? "do zrobienia" : "zrobione")
    }
}
