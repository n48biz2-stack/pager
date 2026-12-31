import Foundation

extension Export {
    /// Stan dla widgetu Trening, zostaje w telefonie.
    static func gym(_ lines: [String], _ spec: Gym.Spec, taken: [String], calendar: Calendar = .current) -> Gym {
        var g = Gym(rows: Plan.all.map { e in
            let p = spec.plan[e.id] ?? [], s = spec.start[e.id] ?? []
            return Gym.Row(id: e.id, name: Plan.spoken(e), sets: p.count == 3 ? p[0] : 3, lo: p.count == 3 ? p[1] : 6, hi: p.count == 3 ? p[2] : 10, body: e.bodyweight,
                           start: s.first ?? nil, startReps: (s.count > 1 ? s[1] : nil).map { Int($0) })
        }, taken: taken)
        for x in Talk.before.split(separator: ",") { let p = x.split(separator: " "); g.add(String(p[0]), Num(kg: Double(p[1])!, reps: Int(p[2])!), "2026-12-28") }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = calendar.timeZone; f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        for line in lines {
            let p = line.components(separatedBy: " | "), n = p.count == 4 ? p[3].components(separatedBy: " x ") : []
            guard n.count == 2, let when = f.date(from: p[0]), let kg = Double(n[0].replacingOccurrences(of: ",", with: ".")), let reps = Int(n[1]) else { continue }
            g.add(p[1], Num(kg: kg, reps: reps), Board.day(when, calendar))
        }
        return g
    }
}
