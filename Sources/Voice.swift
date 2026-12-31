import AVFoundation
import CryptoKit

/// Mówi zdanie po zdaniu głosem Pagera. Gotowe zdania leżą na telefonie, więc początek pada od razu, a reszta liczy się w tym czasie.
/// Gdy silnik nie zdąży albo zawiedzie, oddaje resztę zdań przez `failed` i mówi je głos systemowy.
final class Voice: NSObject, AVAudioPlayerDelegate {
    var note: (String) -> Void = { _ in }
    var started: () -> Void = {}
    var done: () -> Void = {}
    var failed: (String) -> Void = { _ in }
    private(set) var ready = false

    private let queue = DispatchQueue(label: "pager.glos", qos: .userInitiated)
    private var speech: Speech?          // tylko na queue
    private let lock = NSLock()
    private var current = 0              // numer wypowiedzi, pod blokadą
    private var lines: [String] = []
    private var clips: [Int: Data] = [:]
    private var index = 0
    private var player: AVAudioPlayer?
    private static let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("glos-4")

    func load() {
        queue.async { [weak self] in
            guard let self else { return }
            let t = Date()
            try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
            for old in ["glos-2", "glos-3"] { try? FileManager.default.removeItem(at: Self.dir.deletingLastPathComponent().appendingPathComponent(old)) }
            Self.trim()
            self.speech = Bundle.main.path(forResource: "glos", ofType: nil).flatMap { Speech(folder: $0) }
            let ok = self.speech != nil, took = Date().timeIntervalSince(t), memory = Self.memory()
            DispatchQueue.main.async {
                self.ready = ok
                self.note(ok ? String(format: "głos gotowy po %.1f s, pamięć %d MB", took, memory) : "BŁĄD: głos Pagera się nie wczytał, mówi systemowy")
            }
            if ok { self.prepare(Phrases.fixed[...]) }
        }
    }

    /// Po jednym zdaniu, żeby prawdziwa wypowiedź mogła wejść w środek.
    private func prepare(_ rest: ArraySlice<String>) {
        guard let s = rest.first else { return }
        queue.async { [weak self] in
            if !FileManager.default.fileExists(atPath: Self.file(s).path) { _ = self?.clip(s, keep: true) }
            self?.prepare(rest.dropFirst())
        }
    }

    /// Wołać z głównego wątku. `keep` tylko dla zdań bez prywatnej treści.
    func say(_ sentences: [(text: String, keep: Bool)]) {
        let mine = next()
        player?.stop()
        player = nil
        lines = sentences.map(\.text)
        clips = [:]
        index = 0
        for (i, s) in sentences.enumerated() {
            if let d = try? Data(contentsOf: Self.file(s.text)) { clips[i] = d; continue }
            queue.async { [weak self] in
                guard let self, self.isCurrent(mine) else { return }
                let t = Date(), made = self.clip(s.text, keep: s.keep), took = Date().timeIntervalSince(t)
                DispatchQueue.main.async {
                    guard self.isCurrent(mine) else { return }
                    guard let made else { self.giveUp("silnik nie oddał dźwięku"); return }
                    self.note(String(format: "głos: %.1f s mowy, liczone %.1f s", made.1, took))
                    self.clips[i] = made.0
                    if self.player == nil, self.index == i { self.play() }
                }
            }
        }
        play()
    }

    func stop() {
        _ = next()
        player?.stop()
        player = nil
        lines = []
    }

    private func play() {
        guard index < lines.count else { player = nil; lines = []; done(); return }
        guard let data = clips[index] else {
            player = nil
            let (mine, waiting) = (now(), index)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                guard let self, self.isCurrent(mine), self.index == waiting, self.player == nil else { return }
                self.giveUp("liczenie trwa za długo")
            }
            return
        }
        guard let p = try? AVAudioPlayer(data: data) else { giveUp("nie da się odtworzyć"); return }
        p.delegate = self
        player = p
        started()
        if !p.play() { giveUp("odtwarzanie nie ruszyło") }
    }

    private func giveUp(_ why: String) {
        let rest = lines[min(index, lines.count)...].joined(separator: " ")
        stop()
        note("głos systemowy zamiast Pagera: \(why)")
        failed(rest)
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        DispatchQueue.main.async {
            guard p === self.player else { return }
            self.index += 1
            self.play()
        }
    }

    // MARK: Pomocnicze

    private func next() -> Int { lock.lock(); defer { lock.unlock() }; current += 1; return current }
    private func now() -> Int { lock.lock(); defer { lock.unlock() }; return current }
    private func isCurrent(_ n: Int) -> Bool { now() == n }

    private func clip(_ text: String, keep: Bool) -> (Data, Double)? {
        guard let made = speech?.make(text) else { return nil }
        if keep { try? made.wav.write(to: Self.file(text), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        return (made.wav, made.seconds)
    }

    private static func file(_ text: String) -> URL {
        dir.appendingPathComponent(SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".wav")
    }

    /// Najwyżej 250 zdań, około 60 MB; najstarsze odpadają.
    private static func trim() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]), files.count > 250 else { return }
        let age = { (u: URL) in (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        for f in files.sorted(by: { age($0) < age($1) }).prefix(files.count - 200) { try? FileManager.default.removeItem(at: f) }
    }

    static func memory() -> Int {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return r == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
    }
}
