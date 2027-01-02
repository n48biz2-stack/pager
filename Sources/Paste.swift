import Foundation

/// Cały trening wklejony jako zwykły tekst: nazwa ćwiczenia, pod nią serie „147x10". „Jak ostatnio" przepisuje poprzedni wynik.
struct Paste: Equatable {
    var sets: [SetEntry] = [], unknown: [String] = []

    private static let pair = try! NSRegularExpression(pattern: #"(?:(\d+(?:[.,]\d+)?)\s*(?:kg)?\s*)?[x×*]\s*(\d{1,2})(?!\d)|(\d+(?:[.,]\d+)?)\s*(?:kg)?\s+na\s+(\d{1,2})(?!\d)"#, options: .caseInsensitive)

    static func parse(_ text: String, last: (Exercise) -> [SetEntry]) -> Paste {
        // Ta sama nazwa bywa w dwóch treningach, więc wygrywa ten, z którego pochodzi najwięcej pozostałych ćwiczeń.
        let names = text.split(whereSeparator: \.isNewline).map { Parser.tokens(head(String($0))).map(\.norm) }.filter { !$0.isEmpty }
        func score(_ w: String) -> Int { names.filter { n in Plan.ties(n).contains { $0.workout == w } && Set(Plan.ties(n).map(\.workout)).count == 1 }.count }
        let order = Plan.order.enumerated().sorted { (score($0.element), -$0.offset) > (score($1.element), -$1.offset) }.map(\.element)

        var out = Paste(), now: Exercise?
        for raw in text.split(whereSeparator: \.isNewline).map(String.init) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let w = Parser.tokens(head(line)).map(\.norm).filter { $0.contains { $0.isLetter } }, found = pairs(line)
            if found.isEmpty, w.contains(where: { $0.hasPrefix("ostatni") || $0.hasPrefix("poprzedni") }) {
                let neck = w.contains { $0.hasPrefix("szy") } && !w.contains { $0.hasPrefix("przod") || $0.hasPrefix("tyl") }
                let list = neck ? Plan.all.filter { e in e.workout == order[0] && e.aliases.contains { $0.contains("szy") } } : [Plan.match(w, preference: order) ?? now].compactMap { $0 }
                let add = list.flatMap { e in last(e).map { SetEntry(id: e.id, kg: $0.kg, reps: $0.reps) } }
                if add.isEmpty { out.unknown.append(line) } else { out.sets += add }
                continue
            }
            if !w.isEmpty {
                now = Plan.match(w, preference: order)
                if now == nil { out.unknown.append(line); continue }
            }
            guard let e = now else { out.unknown.append(line); continue }
            if found.isEmpty, w.isEmpty { out.unknown.append(line) }
            for (kg, reps) in found {
                guard kg != nil || e.bodyweight, (0...500).contains(kg ?? 0), (1...50).contains(reps) else { out.unknown.append(line); continue }
                out.sets.append(SetEntry(id: e.id, kg: kg ?? 0, reps: reps))
            }
        }
        return out
    }

    /// Tekst przed pierwszą serią.
    private static func head(_ s: String) -> String {
        let n = s as NSString
        return pair.firstMatch(in: s, range: NSRange(location: 0, length: n.length)).map { n.substring(to: $0.range.location) } ?? s
    }
    private static func pairs(_ s: String) -> [(Double?, Int)] {
        let n = s as NSString
        func at(_ r: NSRange) -> String? { r.location == NSNotFound ? nil : n.substring(with: r).replacingOccurrences(of: ",", with: ".") }
        return pair.matches(in: s, range: NSRange(location: 0, length: n.length)).compactMap { m in
            guard let reps = (at(m.range(at: 2)) ?? at(m.range(at: 4))).flatMap({ Int($0) }) else { return nil }
            return ((at(m.range(at: 1)) ?? at(m.range(at: 3))).flatMap { Double($0) }, reps)
        }
    }

    /// Do sprawdzenia przed zapisem, po jednym ćwiczeniu w wierszu.
    var preview: String {
        var ids: [String] = []
        for s in sets where !ids.contains(s.id) { ids.append(s.id) }
        let rows = ids.map { id in (Plan.find(id)?.name ?? id) + ": " + sets.filter { $0.id == id }.map { Parser.show($0.kg) + "×\($0.reps)" }.joined(separator: ", ") }
        return (rows + (unknown.isEmpty ? [] : ["", "Nie rozumiem: " + unknown.joined(separator: "; ")])).joined(separator: "\n")
    }
}
