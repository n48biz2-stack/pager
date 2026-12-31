import SwiftUI

struct GymTap { let kind: String, id: String, by: Double }

/// Widget Trening: ćwiczenie ze zdjęciami, wskazówką i sugestią, a po dotknięciu lista całego treningu. Same odcienie bieli, tak jak w Tablicy.
struct GymView<Tap: View>: View {
    enum Size { case medium, large, tall }
    let g: GymNow, size: Size, info: [String: Gym.Info]
    let photo: (_ id: String, _ end: Bool) -> AnyView?
    @ViewBuilder let tap: (_ t: GymTap, _ label: AnyView) -> Tap
    private let ink = Color.white, gray = Color.white.opacity(0.6)

    var body: some View {
        if let r = g.row {
            switch size {
            case .medium: small(r)
            case .large: if g.box.list == true { all(r) } else { card(r) }
            case .tall:
                VStack(spacing: 12) {
                    card(r)
                    if g.box.list == true { rows(r).frame(height: 214) } else { ahead(r) }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Trening").font(.system(size: 17, weight: .bold)).foregroundStyle(ink)
                Text("Otwórz raz Pagera").font(.system(size: 13)).foregroundStyle(gray)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func num(_ n: Num, _ r: Gym.Row) -> String {
        let kg: String = n.kg == 0 ? (r.body ? "" : "0 ") : Gym.show(n.kg) + " "
        return kg + "× \(n.reps)"
    }
    private func full(_ n: Num, _ r: Gym.Row) -> String { (n.kg == 0 && r.body ? "" : Gym.show(n.kg) + " kg ") + "× \(n.reps)" }
    private func name(_ r: Gym.Row) -> String { info[r.id].map(\.name).flatMap { $0.isEmpty ? nil : $0 } ?? r.name }

    private var head: some View {
        HStack(spacing: 8) {
            button("arrow.left", "Poprzednie ćwiczenie", .init(kind: "step", id: "", by: -1)).frame(width: 40)
            tap(.init(kind: "workout", id: "", by: 0), AnyView(HStack(spacing: 6) {
                Text((Gym.titles[g.workout] ?? "") + " · \(g.ready) z \(g.list.count)").font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 12, weight: .bold)).opacity(0.6)
            }.foregroundStyle(ink).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())))
            button("list.bullet", "Lista ćwiczeń", .init(kind: "list", id: "", by: 0)).frame(width: 40)
            button("arrow.right", "Następne ćwiczenie", .init(kind: "step", id: "", by: 1)).frame(width: 40)
        }.frame(height: 34)
    }

    // Rozbite na małe kawałki, bo jednego dużego wyrażenia kompilator nie umie policzyć.
    private func card(_ r: Gym.Row) -> some View {
        let x: Gym.Info = info[r.id] ?? Gym.Info()
        return VStack(alignment: .leading, spacing: 0) {
            head
            Text(name(r)).font(.system(size: 17, weight: .bold)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.7).padding(.top, 8)
            Text(meta(r, x)).font(.system(size: 13)).foregroundStyle(gray).lineLimit(1).minimumScaleFactor(0.7).padding(.top, 2)
            results(r).padding(.top, 8)
            guide(r, x).padding(.vertical, 8)
            controls(r)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func meta(_ r: Gym.Row, _ x: Gym.Info) -> String {
        var parts: [String] = ["\(r.sets) × \(r.lo)–\(r.hi)"]
        if !x.rir.isEmpty { parts.append("RIR " + x.rir) }
        if !x.rest.isEmpty { parts.append("przerwa " + x.rest) }
        if !x.tempo.isEmpty { parts.append(x.tempo) }
        return parts.joined(separator: " · ")
    }

    private func results(_ r: Gym.Row) -> some View {
        var label = "Poprzednio", value = r.start.map { Gym.show($0) + " kg" } ?? "Brak wyniku"
        if let d = g.done(r) { label = "Dziś, seria \(d.count) z \(r.sets)"; value = full(d.last, r) }
        else if let b = g.before(r) {
            let month = b.day.dropFirst(5).prefix(2), day = Int(b.day.suffix(2)) ?? 0
            label = "Poprzednio · \(day).\(month)"
            value = full(b.best, r)
        }
        let a = Gym.advice(r, g.today)
        return HStack(spacing: 12) { pair(label, value); pair(a.1, full(a.0, r)) }
    }

    private func pair(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 12)).foregroundStyle(gray).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.system(size: 17, weight: .bold)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func guide(_ r: Gym.Row, _ x: Gym.Info) -> some View {
        let a = photo(r.id, false), b = photo(r.id, true), text = x.how.isEmpty ? x.note : x.how
        if size == .tall {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { frame(a); frame(b) }.frame(maxHeight: .infinity)
                Text(text).font(.system(size: 14)).foregroundStyle(ink).lineLimit(3).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: .infinity)
        } else {
            HStack(spacing: 8) {
                frame(a).frame(width: 96)
                frame(b).frame(width: 96)
                Text(text).font(.system(size: 12)).foregroundStyle(ink).minimumScaleFactor(0.75).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }.frame(maxHeight: .infinity)
        }
    }

    private func frame(_ p: AnyView?) -> some View {
        Color.white.opacity(0.06).overlay { p }.clipShape(RoundedRectangle(cornerRadius: 10))
    }

    /// Cały trening zamiast ćwiczenia.
    private func all(_ r: Gym.Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            rows(r).padding(.vertical, 6)
            controls(r)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func rows(_ r: Gym.Row) -> some View {
        VStack(spacing: 0) { ForEach(g.list) { x in tap(.init(kind: "pick", id: x.id, by: 0), AnyView(line(x, x.id == r.id))).frame(maxHeight: .infinity) } }
    }
    /// Trzy następne ćwiczenia pod kartą.
    private func ahead(_ r: Gym.Row) -> some View {
        let i = g.list.firstIndex { $0.id == r.id } ?? 0, next = Array((g.list.dropFirst(i + 1) + g.list.prefix(i)).filter { g.done($0) == nil }.prefix(3))
        return VStack(spacing: 2) { ForEach(next) { x in tap(.init(kind: "pick", id: x.id, by: 0), AnyView(line(x, false))).frame(height: 26) } }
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
