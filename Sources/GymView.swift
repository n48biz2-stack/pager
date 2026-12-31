import SwiftUI

struct GymTap { let kind: String, id: String, by: Double }

/// Widget Trening: lista ćwiczeń dnia i zapis serii. Same odcienie bieli, tak jak w Tablicy.
struct GymView<Tap: View>: View {
    let g: GymNow, large: Bool
    @ViewBuilder let tap: (_ t: GymTap, _ label: AnyView) -> Tap
    private let ink = Color.white, gray = Color.white.opacity(0.6)

    var body: some View {
        if let r = g.row {
            if large { big(r) } else { small(r) }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Trening").font(.system(size: 17, weight: .bold)).foregroundStyle(ink)
                Text("Otwórz raz Pagera").font(.system(size: 13)).foregroundStyle(gray)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func num(_ n: Num, _ r: Gym.Row) -> String { (n.kg == 0 ? (r.body ? "" : "0 ") : Gym.show(n.kg) + " ") + "× \(n.reps)" }

    private func big(_ r: Gym.Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(Gym.titles[g.workout] ?? "").font(.system(size: 17, weight: .bold)).foregroundStyle(ink)
                Text("\(g.ready) z \(g.list.count)").font(.system(size: 15)).foregroundStyle(gray)
                Spacer(minLength: 4)
                button("arrow.left.arrow.right", "Inny trening", .init(kind: "workout", id: "", by: 0)).frame(width: 40)
            }.frame(height: 30)
            VStack(spacing: 0) {
                ForEach(g.list) { x in tap(.init(kind: "pick", id: x.id, by: 0), AnyView(line(x, x.id == r.id))).frame(maxHeight: .infinity) }
            }.padding(.vertical, 6)
            controls(r)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func line(_ x: Gym.Row, _ now: Bool) -> some View {
        let d = g.done(x), was = g.was(x)
        return HStack(spacing: 8) {
            Image(systemName: d == nil ? "circle" : d!.count >= x.sets ? "checkmark.circle.fill" : "circle.lefthalf.filled").font(.system(size: 13, weight: .semibold)).frame(width: 16)
            Text(x.name).font(.system(size: 13, weight: now ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Text(d.map { num($0.best, x) + "  \($0.count)/\(x.sets)" } ?? was.map { num($0, x) } ?? "\(x.sets) × \(x.lo)–\(x.hi)").font(.system(size: 13, weight: d == nil ? .regular : .semibold)).monospacedDigit().opacity(d == nil && !now ? 0.75 : 1)
        }
        .foregroundStyle(now || d == nil ? ink : gray)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if now { RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.14)) } }
        .contentShape(Rectangle())
    }

    private func small(_ r: Gym.Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.system(size: 15, weight: .bold)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.7)
                    Text(g.done(r).map { "Dziś \($0.count) z \(r.sets)" } ?? g.was(r).map { "Było " + num($0, r) } ?? "\(r.sets) × \(r.lo)–\(r.hi)").font(.system(size: 13)).foregroundStyle(gray)
                }
                Spacer(minLength: 4)
                button("chevron.left", "Poprzednie", .init(kind: "step", id: "", by: -1)).frame(width: 40)
                button("chevron.right", "Następne", .init(kind: "step", id: "", by: 1)).frame(width: 40)
            }.frame(height: 36)
            controls(r)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func controls(_ r: Gym.Row) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                text("−2,5", .init(kind: "kg", id: "", by: -2.5)).frame(width: 60)
                Text(Gym.show(g.value.kg) + " kg").font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(ink).frame(maxWidth: .infinity)
                text("+2,5", .init(kind: "kg", id: "", by: 2.5)).frame(width: 60)
            }.frame(height: 36)
            HStack(spacing: 8) {
                text("−1", .init(kind: "reps", id: "", by: -1)).frame(width: 60)
                Text("× \(g.value.reps)").font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(ink).frame(maxWidth: .infinity)
                text("+1", .init(kind: "reps", id: "", by: 1)).frame(width: 60)
                text("Zapisz", .init(kind: "save", id: "", by: 0), strong: true).frame(width: 104)
            }.frame(height: 36)
        }
    }

    private func pad<V: View>(_ v: V, _ strong: Bool) -> AnyView {
        AnyView(v.foregroundStyle(ink).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(strong ? 0.3 : 0.14))).contentShape(Rectangle()))
    }
    private func text(_ s: String, _ t: GymTap, strong: Bool = false) -> some View { tap(t, pad(Text(s).font(.system(size: 15, weight: strong ? .bold : .semibold)), strong)) }
    private func button(_ icon: String, _ label: String, _ t: GymTap) -> some View { tap(t, pad(Image(systemName: icon).font(.system(size: 14, weight: .bold)).accessibilityLabel(label), false)) }
}
