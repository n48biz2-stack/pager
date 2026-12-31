import Foundation

/// Silnik głosu: Supertonic 3, głos numer 10, w całości na telefonie. Zamienia zdanie na plik WAV w pamięci.
/// Nie używać z dwóch wątków naraz.
final class Speech {
    private let tts: OpaquePointer
    static let sid: Int32 = 9, steps: Int32 = 10

    init?(folder: String) {
        func path(_ name: String) -> UnsafePointer<CChar>? {
            let p = folder + "/" + name
            return FileManager.default.fileExists(atPath: p) ? UnsafePointer(strdup(p)) : nil
        }
        guard let duration = path("duration_predictor.int8.onnx"), let text = path("text_encoder.int8.onnx"), let vector = path("vector_estimator.int8.onnx"),
              let vocoder = path("vocoder.int8.onnx"), let json = path("tts.json"), let index = path("unicode_indexer.bin"), let voice = path("voice.bin") else { return nil }
        var c = SherpaOnnxOfflineTtsConfig()
        c.model.supertonic.duration_predictor = duration
        c.model.supertonic.text_encoder = text
        c.model.supertonic.vector_estimator = vector
        c.model.supertonic.vocoder = vocoder
        c.model.supertonic.tts_json = json
        c.model.supertonic.unicode_indexer = index
        c.model.supertonic.voice_style = voice
        c.model.num_threads = 2
        c.model.provider = UnsafePointer(strdup("cpu"))
        c.max_num_sentences = 1
        guard let t = SherpaOnnxCreateOfflineTts(&c) else { return nil }
        tts = t
    }

    deinit { SherpaOnnxDestroyOfflineTts(tts) }

    /// Zwraca WAV i długość w sekundach.
    func make(_ sentence: String) -> (wav: Data, seconds: Double)? {
        // Model zna „ś" jako „s" i osobną kreskę. Bez tego rozkładu biblioteka gubi polskie litery i głos brzmi obco.
        let text = sentence.decomposedStringWithCompatibilityMapping
        var g = SherpaOnnxGenerationConfig()
        g.silence_scale = 0.2
        g.speed = 1
        g.sid = Self.sid
        g.num_steps = Self.steps
        let result = "{\"lang\": \"pl\"}".withCString { extra -> UnsafePointer<SherpaOnnxGeneratedAudio>? in
            g.extra = extra
            return SherpaOnnxOfflineTtsGenerateWithConfig(tts, text, &g, nil, nil)
        }
        guard let audio = result else { return nil }
        defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio) }
        guard audio.pointee.n > 0, let samples = audio.pointee.samples else { return nil }
        return Self.wav(Array(UnsafeBufferPointer(start: samples, count: Int(audio.pointee.n))), rate: Int(audio.pointee.sample_rate))
    }

    /// Obcina ciszę z brzegów, wyrównuje głośność i zostawia krótką przerwę po zdaniu.
    static func wav(_ x: [Float], rate: Int) -> (wav: Data, seconds: Double)? {
        guard rate > 0, let a = x.firstIndex(where: { abs($0) > 0.01 }), let b = x.lastIndex(where: { abs($0) > 0.003 }) else { return nil }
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
