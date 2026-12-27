import AVFoundation
import Speech
import UserNotifications

/// Słucha bez przerwy przez słuchawkę, łapie "zapisz serię", zapisuje i odpowiada głosem.
/// Każde zdarzenie trafia do pliku pager-log.txt, żeby było widać, kiedy i dlaczego przestał słuchać.
final class Listener: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var running = false
    @Published var input = "brak"
    @Published var level: Float = -120
    @Published var heard = ""
    @Published var saved: [String] = []
    @Published var log: [String] = []
    @Published var startedAt: Date?

    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let logURL = Listener.docs.appendingPathComponent("pager-log.txt")
    let setsURL = Listener.docs.appendingPathComponent("serie.txt")

    private let phrase = "zapisz seri"
    private let session = AVAudioSession.sharedInstance()
    private let synth = AVSpeechSynthesizer()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pl-PL"))
    private var engine = AVAudioEngine()
    private var task: SFSpeechRecognitionTask?
    private var taskStart = Date()
    private var generation = 0
    private var timer: Timer?
    private var pending: String?
    private var pendingSince = Date()
    private var pendingChanged = Date()
    private var speaking = false
    private var lastMinute = Date()
    private var lastHello = Date()
    private var retryAt: Date?
    private var silentWarned = false

    // Dzielone z wątkiem audio, zawsze pod blokadą.
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var peak: Float = -120
    private var minutePeak: Float = -120
    private var lastBuffer = Date()
    private var lastSound = Date()

    override init() {
        super.init()
        synth.delegate = self
        saved = Self.lines(setsURL)
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(routeChanged), name: AVAudioSession.routeChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(engineChanged), name: .AVAudioEngineConfigurationChange, object: nil)
    }

    // MARK: Start i stop

    func start() {
        AVAudioApplication.requestRecordPermission { mic in
            SFSpeechRecognizer.requestAuthorization { speech in
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
                    DispatchQueue.main.async {
                        guard mic, speech == .authorized else {
                            self.note("BRAK ZGODY: mikrofon \(mic), mowa \(speech.rawValue)")
                            return
                        }
                        self.begin()
                    }
                }
            }
        }
    }

    private func begin() {
        running = true
        startedAt = Date()
        lastMinute = Date()
        lastHello = Date()
        note("START, rozpoznawanie na telefonie: \(recognizer?.supportsOnDeviceRecognition == true ? "tak" : "nie")")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        restart("start")
        say("Słucham")
    }

    func stop() {
        running = false
        startedAt = nil
        timer?.invalidate()
        timer = nil
        synth.stopSpeaking(at: .immediate)
        speaking = false
        endTask()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        note("STOP")
    }

    // MARK: Dźwięk

    private func restart(_ why: String) {
        guard running else { return }
        do {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            engine = AVAudioEngine()
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .mixWithOthers, .defaultToSpeaker])
            try session.setActive(true)
            if let ear = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
                try session.setPreferredInput(ear)
            }
            let node = engine.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw NSError(domain: "Pager", code: 1, userInfo: [NSLocalizedDescriptionKey: "mikrofon niedostępny"])
            }
            node.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in self?.take(buffer) }
            engine.prepare()
            try engine.start()
            lock.lock()
            lastBuffer = Date()
            lastSound = Date()
            lock.unlock()
            retryAt = nil
            updateInput()
            note("SŁUCHA (\(why)): \(input), \(Int(format.sampleRate)) Hz")
            if !speaking { newTask() }
        } catch {
            if retryAt == nil { alert() }
            retryAt = Date().addingTimeInterval(5)
            note("BŁĄD (\(why)): \(error.localizedDescription)")
        }
    }

    private func take(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
        let db = sum > 0 ? 10 * log10f(sum / Float(buffer.frameLength)) : -120
        lock.lock()
        lastBuffer = Date()
        if sum > 0 { lastSound = Date() }
        peak = max(peak, db)
        minutePeak = max(minutePeak, db)
        let current = request
        lock.unlock()
        current?.append(buffer)
    }

    private func updateInput() {
        input = session.currentRoute.inputs.first.map { "\($0.portName) [\($0.portType.rawValue)]" } ?? "brak"
    }

    // MARK: Rozpoznawanie

    private func newTask() {
        endTask()
        guard running, let recognizer, recognizer.isAvailable else { return }
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        r.contextualStrings = ["zapisz serię", "ciężar"]
        lock.lock()
        request = r
        lock.unlock()
        taskStart = Date()
        let mine = generation
        task = recognizer.recognitionTask(with: r) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, mine == self.generation else { return }
                if let result { self.handle(result.bestTranscription.formattedString) }
                if error != nil || result?.isFinal == true {
                    self.endTask()   // tick() uruchomi następne
                }
            }
        }
    }

    private func endTask() {
        generation += 1
        lock.lock()
        let old = request
        request = nil
        lock.unlock()
        old?.endAudio()
        task?.cancel()
        task = nil
    }

    private func handle(_ text: String) {
        heard = text
        guard let at = text.range(of: phrase, options: [.caseInsensitive, .backwards]) else { return }
        // Za hasłem zostaje reszta słowa "serię", stąd ucięcie do pierwszej spacji.
        let rest = String(text[at.upperBound...].drop(while: { !$0.isWhitespace })).trimmingCharacters(in: .whitespaces)
        if pending == nil {
            pendingSince = Date()
            note("HASŁO usłyszane")
        }
        if pending != rest {
            pending = rest
            pendingChanged = Date()
        }
    }

    private func finish() {
        guard let text = pending else { return }
        let quiet = Date().timeIntervalSince(pendingChanged)
        if text.isEmpty {
            guard Date().timeIntervalSince(pendingSince) > 8 else { return }
            pending = nil
            say("Nie usłyszałem serii")
            return
        }
        guard quiet > 1.8 else { return }
        pending = nil
        let line = "\(Self.stamp()) \(text)"
        Self.append(line, to: setsURL)
        saved.append(line)
        note("ZAPISANE: \(text)")
        say("Zapisane. \(text)")
    }

    // MARK: Mowa

    private func say(_ text: String) {
        speaking = true
        endTask()
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "pl-PL")
        synth.speak(u)
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { spoken() }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { spoken() }
    private func spoken() {
        DispatchQueue.main.async {
            self.speaking = false
            if self.running { self.newTask() }
        }
    }

    // MARK: Pilnowanie

    private func tick() {
        guard running else { return }
        let now = Date()
        lock.lock()
        let shown = peak
        peak = -120
        let buffer = lastBuffer
        let sound = lastSound
        lock.unlock()
        level = shown
        finish()

        if let at = retryAt {
            if now >= at { restart("ponowna próba") }
            return
        }
        if now.timeIntervalSince(buffer) > 5 {
            restart("brak dźwięku z mikrofonu")
            return
        }
        // Same zera: iOS potrafi oddawać ciszę, choć nagrywanie formalnie trwa.
        if now.timeIntervalSince(sound) > 20 {
            if !silentWarned { note("SAME ZERA z mikrofonu od 20 s"); alert() }
            silentWarned = true
            restart("same zera")
            return
        }
        silentWarned = false

        if !speaking, pending == nil, task == nil || now.timeIntervalSince(taskStart) > 50 { newTask() }
        if now.timeIntervalSince(lastMinute) >= 60 {
            lastMinute = now
            lock.lock()
            let loudest = minutePeak
            minutePeak = -120
            lock.unlock()
            note("żyje, najgłośniej \(Int(loudest)) dB, \(input)")
        }
        if now.timeIntervalSince(lastHello) >= 600, pending == nil, !speaking {
            lastHello = now
            say("Słucham")
        }
    }

    @objc private func interrupted(_ n: Notification) {
        let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0
        DispatchQueue.main.async {
            guard self.running else { return }
            if AVAudioSession.InterruptionType(rawValue: raw) == .began {
                self.note("PRZERWANE przez system (np. rozmowa lub Siri)")
                self.endTask()
                self.retryAt = Date().addingTimeInterval(5)
            } else {
                self.note("koniec przerwania")
                self.restart("po przerwaniu")
            }
        }
    }

    @objc private func routeChanged(_ n: Notification) {
        DispatchQueue.main.async {
            guard self.running else { return }
            let before = self.input
            self.updateInput()
            if before != self.input { self.note("zmiana mikrofonu: \(before) -> \(self.input)") }
        }
    }

    @objc private func engineChanged(_ n: Notification) {
        DispatchQueue.main.async {
            // Własny restart też wysyła to powiadomienie, dlatego tylko gdy silnik naprawdę stoi.
            guard self.running, self.retryAt == nil, !self.engine.isRunning else { return }
            self.restart("zmiana dźwięku")
        }
    }

    private func alert() {
        let c = UNMutableNotificationContent()
        c.title = "Pager nie słucha"
        c.body = "Otwórz aplikację, żeby wznowić."
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "stop", content: c, trigger: nil))
    }

    // MARK: Pliki

    private func note(_ text: String) {
        let line = "\(Self.stamp()) \(text)"
        log.append(line)
        if log.count > 200 { log.removeFirst(log.count - 200) }
        Self.append(line, to: logURL)
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
    }

    private static func lines(_ url: URL) -> [String] {
        ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private static func append(_ line: String, to url: URL) {
        let data = Data((line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            // Domyślna ochrona blokuje pliki przy zablokowanym ekranie, a tu zapisujemy właśnie wtedy.
            try? data.write(to: url, options: .completeFileProtectionUntilFirstUserAuthentication)
        }
    }
}
