import Foundation

/// Ramki opaski Whoop 5.0 i MG. Fakty o protokole opisali wearable5.0 (MIT), whoop-vault (MIT) i Goose, kod jest własny.
/// Pager zna tylko dwa polecenia: przywitanie i wibrację. Ustawień, danych ani oprogramowania opaski nie rusza.
enum BandWire {
    enum Buzz { case tap, double, triple, long
        var effects: [UInt8] { switch self { case .tap: [14]; case .double: [47, 152, 47]; case .triple: [47, 152, 47, 152, 47]; case .long: [47, 47, 152, 47, 47] } }
    }

    static func hello(_ seq: UInt8) -> Data { frame(145, seq, [1]) }
    static func buzz(_ b: Buzz, _ seq: UInt8) -> Data { frame(19, seq, [1] + b.effects + [UInt8](repeating: 0, count: 11 - b.effects.count)) }

    static func frame(_ command: UInt8, _ seq: UInt8, _ args: [UInt8]) -> Data {
        var body: [UInt8] = [35, seq, command] + args
        while body.count % 4 != 0 { body.append(0) }
        let n = UInt16(body.count + 4)
        var head: [UInt8] = [0xAA, 1, UInt8(n & 255), UInt8(n >> 8), 0, 1]
        let c = crc16(head), d = crc32(body)
        head += [UInt8(c & 255), UInt8(c >> 8)]
        return Data(head + body + (0..<4).map { UInt8(truncatingIfNeeded: d >> (8 * $0)) })
    }

    /// Czas podwójnego stuknięcia według opaski, albo nil, gdy to inne zdarzenie.
    static func tap(_ data: Data) -> UInt32? { event(data).flatMap { $0.id == 14 ? $0.at : nil } }

    static func event(_ data: Data) -> (id: Int, at: UInt32)? {
        let b = [UInt8](data)
        guard b.count >= 20, b[0] == 0xAA, b[1] == 1, b[8] == 48, headOK(b) else { return nil }
        let id = Int(b[10]) + Int(b[11]) * 256
        return (id, u32(b, 12))
    }

    static func headOK(_ b: [UInt8]) -> Bool {
        let c = UInt16(b[6]) + UInt16(b[7]) * 256
        return crc16(Array(b[0..<6])) == c
    }
    static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        var v: UInt32 = 0
        for k in (0..<4).reversed() { v = v << 8 | UInt32(b[i + k]) }
        return v
    }

    static func crc16(_ b: [UInt8]) -> UInt16 {
        b.reduce(0xFFFF) { c, x in (0..<8).reduce(c ^ UInt16(x)) { v, _ in v & 1 == 1 ? (v >> 1) ^ 0xA001 : v >> 1 } }
    }
    static func crc32(_ b: [UInt8]) -> UInt32 {
        ~b.reduce(0xFFFF_FFFF as UInt32) { c, x in (0..<8).reduce(c ^ UInt32(x)) { v, _ in v & 1 == 1 ? (v >> 1) ^ 0xEDB8_8320 : v >> 1 } }
    }

    /// „3–4 min" to 180 sekund: opaska daje znać, gdy można już zaczynać.
    static func rest(_ s: String) -> Double? {
        guard let n = Double(s.prefix { $0.isNumber }) else { return nil }
        return s.hasSuffix("min") ? n * 60 : s.hasSuffix("s") ? n : nil
    }
}
