import Foundation

/// Przypomnienia zapisane w samej opasce: wibruje o czasie także wtedy, gdy telefon uśpił Pagera albo leży daleko.
/// Opaska ma sześć alarmów. Pierwszego Pager nigdy nie rusza, bo tam zwykle siedzi budzik Whoop, a w pozostałych omija wszystko, czego sam nie wpisał.
enum BandPlan {
    struct Want: Equatable {
        var at: UInt32, pulses: Int, again: UInt8 = 0
        /// Bez podanej liczby: przypomnienie to dwa impulsy, termin trzy, całość dwa razy.
        init(at: UInt32, term: Bool) { self.at = at; pulses = term ? 3 : 2; again = 1 }
        init(at: UInt32, pulses: Int) { self.at = at; self.pulses = pulses }
    }
    /// Do czterech impulsów mieści się w jednym wzorze, więcej to powtórzenia pojedynczego.
    static func pattern(_ n: Int) -> (effects: [UInt8], again: UInt8) {
        n <= 4 ? (Array(Array(repeating: [47, 152] as [UInt8], count: max(1, n)).joined().dropLast()), 0) : ([47, 152], UInt8(min(6, n) - 1))
    }
    static func now(_ n: Int, _ seq: UInt8) -> Data {
        let p = pattern(n), zeros = [UInt8](repeating: 0, count: 10 - p.effects.count)
        return BandWire.frame(19, seq, [1] + p.effects + zeros + [p.again])
    }
    struct Steps: Equatable { var set: [Int: Want] = [:], clear: [Int] = [], mine: [Int: UInt32] = [:], skipped = 0 }
    static let slots = 1...6

    static func steps(read: [Int: UInt32], mine: [Int: UInt32], want: [Want], now: UInt32) -> Steps {
        var s = Steps()
        let foreign = read.filter { $0.value > now && ($0.key == 1 || mine[$0.key] != $0.value) }
        let own = read.filter { $0.key != 1 && $0.value > now && mine[$0.key] == $0.value }
        // Blisko cudzego alarmu nic nie wpisuję, bo opaska zagrałaby tylko jeden z nich.
        var next: [Want] = []
        for w in want.sorted(by: { $0.at < $1.at }) where w.at > now + 20 {
            if foreign.values.contains(where: { abs(Int64($0) - Int64(w.at)) < 180 }) { s.skipped += 1; continue }
            if let l = next.last, w.at - l.at < 60 { continue }
            next.append(w)
        }
        var free = slots.filter { $0 != 1 && read[$0] != nil && foreign[$0] == nil }
        next = Array(next.prefix(free.count))
        for (k, t) in own where next.contains(where: { $0.at == t }) && !s.mine.values.contains(t) { s.mine[k] = t; free.removeAll { $0 == k } }
        for w in next where !s.mine.values.contains(w.at) {
            guard let k = free.first else { break }
            free.removeFirst()
            s.set[k] = w
            s.mine[k] = w.at
        }
        s.clear = own.keys.filter { s.mine[$0] == nil }.sorted()
        return s
    }

    // MARK: Ramki

    private static func bytes(_ v: UInt32) -> [UInt8] {
        [UInt8(v & 255), UInt8(v >> 8 & 255), UInt8(v >> 16 & 255), UInt8(v >> 24)]
    }
    static func read(_ slot: Int, _ seq: UInt8) -> Data { BandWire.frame(67, seq, [4, UInt8(slot)]) }
    static func clear(_ slot: Int, _ seq: UInt8) -> Data { BandWire.frame(69, seq, [2, UInt8(slot)]) }
    static func set(_ slot: Int, _ w: Want, _ seq: UInt8) -> Data {
        let p = pattern(w.pulses)
        return frame(slot, w.at, p.effects, max(p.again, w.again), seq)
    }
    static func frame(_ slot: Int, _ at: UInt32, _ effects: [UInt8], _ again: UInt8, _ seq: UInt8) -> Data {
        var a: [UInt8] = [4, UInt8(slot)]
        a += bytes(at)
        a += [0, 0]
        a += effects
        a += [UInt8](repeating: 0, count: 8 - effects.count)
        a += [0, 0, again, 30, 0]
        return BandWire.frame(66, seq, a)
    }

    /// Odpowiedź opaski: polecenie, na który numer, wynik (1 to sukces) i treść.
    static func reply(_ data: Data) -> (command: UInt8, seq: UInt8, result: UInt8, body: [UInt8])? {
        let b = [UInt8](data)
        guard b.count >= 17, b[0] == 0xAA, b[1] == 1, b[8] == 36, BandWire.headOK(b) else { return nil }
        return (b[10], b[11], b[12], Array(b[13..<(b.count - 4)]))
    }
    static func time(_ body: [UInt8]) -> (slot: Int, at: UInt32)? {
        guard body.count >= 21, body[0] == 4 else { return nil }
        return (Int(body[1]), BandWire.u32(body, 2))
    }
}
