import Foundation

/// Przypomnienia zapisane w samej opasce: wibruje o czasie także wtedy, gdy telefon uśpił Pagera albo leży daleko.
/// Opaska ma sześć alarmów. Pierwszego Pager nigdy nie rusza, bo tam zwykle siedzi budzik Whoop, a w pozostałych omija wszystko, czego sam nie wpisał.
enum BandPlan {
    struct Want: Equatable { var at: UInt32, term: Bool }
    struct Steps: Equatable { var set: [Int: Want] = [:], clear: [Int] = [], mine: [Int: UInt32] = [:] }
    static let slots = 1...6

    static func steps(read: [Int: UInt32], mine: [Int: UInt32], want: [Want], now: UInt32) -> Steps {
        var s = Steps()
        let foreign = read.filter { $0.value > now && ($0.key == 1 || mine[$0.key] != $0.value) }
        let own = read.filter { $0.key != 1 && $0.value > now && mine[$0.key] == $0.value }
        // Blisko cudzego alarmu nic nie wpisuję, bo opaska zagrałaby tylko jeden z nich.
        var next: [Want] = []
        for w in want.sorted(by: { $0.at < $1.at }) where w.at > now + 20 {
            if foreign.values.contains(where: { abs(Int64($0) - Int64(w.at)) < 180 }) { continue }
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

    static func read(_ slot: Int, _ seq: UInt8) -> Data { BandWire.frame(67, seq, [4, UInt8(slot)]) }
    static func clear(_ slot: Int, _ seq: UInt8) -> Data { BandWire.frame(69, seq, [2, UInt8(slot)]) }
    /// Zwykłe przypomnienie to dwa impulsy, termin trzy, całość powtórzona raz.
    static func set(_ slot: Int, _ w: Want, _ seq: UInt8) -> Data { frame(slot, w.at, w.term ? BandWire.Buzz.triple.effects : BandWire.Buzz.double.effects, 1, seq) }
    static func frame(_ slot: Int, _ at: UInt32, _ effects: [UInt8], _ again: UInt8, _ seq: UInt8) -> Data {
        BandWire.frame(66, seq, [4, UInt8(slot)] + (0..<4).map { UInt8(truncatingIfNeeded: at >> (8 * UInt32($0))) } + [0, 0] + effects + [UInt8](repeating: 0, count: 8 - effects.count) + [0, 0, again, 30, 0])
    }

    /// Odpowiedź opaski: polecenie, na który numer, wynik (1 to sukces) i treść.
    static func reply(_ data: Data) -> (command: UInt8, seq: UInt8, result: UInt8, body: [UInt8])? {
        let b = [UInt8](data)
        guard b.count >= 17, b[0] == 0xAA, b[1] == 1, b[8] == 36, BandWire.crc16(Array(b[0..<6])) == UInt16(b[6]) | UInt16(b[7]) << 8 else { return nil }
        return (b[10], b[11], b[12], Array(b[13..<(b.count - 4)]))
    }
    static func time(_ body: [UInt8]) -> (slot: Int, at: UInt32)? {
        guard body.count >= 21, body[0] == 4 else { return nil }
        return (Int(body[1]), (0..<4).reduce(0) { $0 | UInt32(body[2 + $1]) << (8 * UInt32($1)) })
    }
}
