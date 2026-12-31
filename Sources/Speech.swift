import Foundation

/// Silnik głosu: polski głos Piper „jarvis_wg_glos”, w całości na telefonie. Zamienia zdanie na plik WAV w pamięci.
/// Nie używać z dwóch wątków naraz.
final class Speech {
    private let tts: OpaquePointer

    init?(folder: String) {
        func path(_ name: String) -> UnsafePointer<CChar>? {
            let p = folder + "/" + name
            return FileManager.default.fileExists(atPath: p) ? UnsafePointer(strdup(p)) : nil
        }
        guard let model = path("pl_PL-jarvis_wg_glos-medium.onnx"), let tokens = path("tokens.txt"), let data = path("espeak-ng-data") else { return nil }
        var c = SherpaOnnxOfflineTtsConfig()
        c.model.vits.model = model
        c.model.vits.tokens = tokens
        c.model.vits.data_dir = data
        c.model.vits.noise_scale = 0.667
        c.model.vits.noise_scale_w = 0.8
        c.model.vits.length_scale = 1
        c.model.num_threads = 2
        c.model.provider = UnsafePointer(strdup("cpu"))
        c.max_num_sentences = 1
        guard let t = SherpaOnnxCreateOfflineTts(&c) else { return nil }
        tts = t
    }

    deinit { SherpaOnnxDestroyOfflineTts(tts) }

    /// Zwraca WAV i długość w sekundach.
    func make(_ sentence: String) -> (wav: Data, seconds: Double)? {
        let result = SherpaOnnxOfflineTtsGenerate(tts, Self.firm(sentence), 0, 1)
        guard let audio = result else { return nil }
        defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio) }
        guard audio.pointee.n > 0, let samples = audio.pointee.samples else { return nil }
        return Self.wav(Array(UnsafeBufferPointer(start: samples, count: Int(audio.pointee.n))), rate: Int(audio.pointee.sample_rate))
    }

    /// Ten głos połyka „s” na początku zdania: „sto dwadzieścia” brzmiało jak „to dwadzieścia”. Podwojona litera to naprawia.
    /// „trz” czyta jak „cz”, więc „trzy” brzmiało jak „czy”. Dłuższe „sz” daje prawdziwe polskie „trz”.
    static func firm(_ sentence: String) -> String {
        let s = sentence.replacingOccurrences(of: "trz", with: "tszsz").replacingOccurrences(of: "Trz", with: "Tszsz")
        let c = Array(s.lowercased().prefix(2))
        guard c.count == 2, c[0] == "s", "tłkpwcn".contains(c[1]) else { return s }
        return String(s.first!) + s
    }

    /// Obcina ciszę z brzegów, wyrównuje głośność i zostawia krótką przerwę po zdaniu.
    static func wav(_ x: [Float], rate: Int) -> (wav: Data, seconds: Double)? {
        guard rate > 0, let a = x.firstIndex(where: { abs($0) > 0.004 }), let b = x.lastIndex(where: { abs($0) > 0.003 }) else { return nil }
        let part = x[max(0, a - rate / 30)...min(x.count - 1, b + rate / 15)]
        let rms = (part.reduce(0) { $0 + $1 * $1 } / Float(part.count)).squareRoot(), top = part.reduce(0) { max($0, abs($1)) }
        guard rms.isFinite, rms > 0 else { return nil }
        let gain = min(0.12 / rms, 0.97 / top)
        var pcm = part.map { Int16(max(-1, min(1, $0 * gain)) * 32767).littleEndian }
        pcm += [Int16](repeating: 0, count: rate / 14)
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(Data("RIFF".utf8)); put(UInt32(36 + pcm.count * 2)); d.append(Data("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        d.append(Data("data".utf8)); put(UInt32(pcm.count * 2))
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        return (wav: d, seconds: Double(pcm.count) / Double(rate))
    }
}
