import AVFoundation
import Speech
import UserNotifications

/// Słucha bez przerwy przez słuchawkę, łapie "zapisz serię", "cofnij serię" i "przypomnij mi", zapisuje i odpowiada głosem.
/// Każde zdarzenie trafia do pliku pager-log.txt, żeby było widać, kiedy i dlaczego przestał słuchać.
struct Reminder: Codable, Identifiable { let id: String; let date: Date; let text: String }

final class Listener: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var running = false
    @Published var input = "brak"
    @Published var level: Float = -120
    @Published var heard = ""
    @Published var saved: [String] = []
    @Published var reminders: [Reminder] = []
    @Published var log: [String] = []
    @Published var startedAt: Date?

    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let logURL = Listener.docs.appendingPathComponent("pager-log.txt")
    let setsURL = Listener.docs.appendingPathComponent("serie.txt")

    let sync = Sync()
    private let remindersURL = Listener.docs.appendingPathComponent("przypomnienia.json")
    private let session = AVAudioSession.sharedInstance()
    private let synth = AVSpeechSynthesizer()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pl-PL"))
    private var engine = AVAudioEngine()
    private var task: SFSpeechRecognitionTask?
    private var taskStart = Date()
    private var generation = 0
    private var timer: Timer?
    private var pending: (Command, String)?
    private var heardAt = Date()
    private var speakingSince = Date()
    private var failures = 0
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
        sync.note = { [weak self] in self?.note($0) }
        loadVoices()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.sync.tick(self.saved)
        }
        saved = Self.lines(setsURL)
        if let d = try? Data(contentsOf: remindersURL), let r = try? JSONDecoder().decode([Reminder].self, from: d) { reminders = r.filter { $0.date > Date() } }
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
            failures = 0
            updateInput()
            note("SŁUCHA (\(why)): \(input), \(Int(format.sampleRate)) Hz")
            if !speaking { newTask() }
        } catch {
            // Najpierw szybkie próby: przełączenie dźwięku trwa zwykle ułamek sekundy.
            failures += 1
            if failures == 4 { alert() }
            retryAt = Date().addingTimeInterval([0.5, 1, 2][min(failures, 3) - 1] + (failures > 3 ? 3 : 0))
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
        r.contextualStrings = ["zapisz serię", "cofnij serię", "przypomnij mi", "ciężar", "OHP", "podchwyt", "młotkowe"] + Plan.all.map(\.name)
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
        if heard != text { heardAt = Date() }
        heard = text
        guard let found = Parser.command(in: text) else { return }
        if pending == nil {
            pendingSince = Date()
            note("HASŁO usłyszane: \(found.0.rawValue)…")
        }
        if pending?.0 != found.0 || pending?.1 != found.1 {
            pending = found
            pendingChanged = Date()
        }
    }

    private func finish() {
        guard let (command, text) = pending else { return }
        let quiet = Date().timeIntervalSince(pendingChanged)
        if command == .undo {
            guard quiet > 1 else { return }
            pending = nil
            undo()
            return
        }
        if text.isEmpty {
            guard Date().timeIntervalSince(pendingSince) > 8 else { return }
            pending = nil
            say(command == .set ? "Nie usłyszałem serii" : "Nie usłyszałem przypomnienia")
            return
        }
        // Gdy wpis jest jeszcze niepełny, czekamy dłużej: ktoś się zastanawia nad liczbą.
        guard quiet > 1.8 else { return }
        if command == .set {
            let entry = Parser.set(text, preference: preference(), recent: recent()?.id)
            guard entry != nil || quiet > 4 else { return }
            pending = nil
            save(entry, text)
        } else {
            let entry = Parser.reminder(text, now: Date())
            guard entry != nil || quiet > 4 else { return }
            pending = nil
            remind(entry, text)
        }
    }

    // MARK: Serie. Wiersz: data godzina | id | nazwa | kg x powtórzenia

    private func parts(_ line: String) -> [String] { line.components(separatedBy: " | ") }

    /// Ostatnie ćwiczenie, jeśli było w ciągu 20 minut.
    private func recent() -> Exercise? {
        guard let l = saved.last(where: { parts($0).count == 4 }), let t = Self.date(parts(l)[0]), Date().timeIntervalSince(t) < 1200 else { return nil }
        return Plan.find(parts(l)[1])
    }

    private func preference() -> [String] {
        guard let l = saved.last(where: { parts($0).count == 4 }), let t = Self.date(parts(l)[0]), let e = Plan.find(parts(l)[1]) else {
            return Plan.preference(current: nil, last: "ua")   // Upper A zrobiony 28.12, zanim powstała ta wersja
        }
        return Plan.preference(current: Date().timeIntervalSince(t) < 4 * 3600 ? e.workout : nil, last: e.workout)
    }

    private func save(_ entry: SetEntry?, _ text: String) {
        guard let entry, let e = Plan.find(entry.id) else {
            let line = "\(Self.stamp()) | ? | \(text.replacingOccurrences(of: "|", with: " "))"
            Self.append(line, to: setsURL)
            saved.append(line)
            note("NIEROZPOZNANE: \(text)")
            say("Nie rozumiem serii. Powiedz nazwę, ciężar, na ile razy.")
            return
        }
        let amount = "\(Parser.show(entry.kg)) x \(entry.reps)"
        let line = "\(Self.stamp()) | \(e.id) | \(e.name) | \(amount)"
        Self.append(line, to: setsURL)
        saved.append(line)
        sync.changed()
        let day = Self.stamp().prefix(10)
        let n = saved.filter { $0.hasPrefix(day) && parts($0).count == 4 && parts($0)[1] == e.id }.count
        note("ZAPISANE: \(e.name) \(amount), seria \(n) (usłyszane: \(text))")
        let weight = entry.kg == 0 ? "bez ciężaru" : Parser.show(entry.kg)
        say("\(e.name), \(weight) na \(entry.reps). Seria \(n).")
    }

    func undo() {
        guard let line = saved.last else { say("Nie ma czego cofnąć"); return }
        saved.removeLast()
        try? Data(saved.map { $0 + "\n" }.joined().utf8).write(to: setsURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        note("COFNIĘTE: \(line)")
        sync.changed()
        let p = parts(line)
        say("Cofnięte. " + (p.count == 4 ? "\(p[2]), \(p[3].replacingOccurrences(of: " x ", with: " na "))" : ""))
    }

    /// Dzisiejsze serie do wklejenia w czacie.
    var today: String {
        let day = Self.stamp().prefix(10)
        return saved.filter { $0.hasPrefix(day) }.joined(separator: "\n")
    }

    // MARK: Przypomnienia

    private func remind(_ entry: ReminderEntry?, _ text: String) {
        guard let entry else {
            note("PRZYPOMNIENIE bez godziny: \(text)")
            say("Nie usłyszałem godziny. Powiedz: przypomnij mi o siedemnastej, i co.")
            return
        }
        let r = Reminder(id: UUID().uuidString, date: entry.date, text: entry.text)
        reminders.append(r)
        reminders.sort { $0.date < $1.date }
        storeReminders()
        let c = UNMutableNotificationContent()
        c.title = "Pager"
        c.body = r.text
        c.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, r.date.timeIntervalSinceNow), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: r.id, content: c, trigger: trigger))
        let f = DateFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.dateFormat = "HH:mm"
        let when = (Calendar.current.isDateInToday(r.date) ? "o " : "jutro o ") + f.string(from: r.date)
        note("PRZYPOMNIENIE \(when): \(r.text)")
        say("Przypomnę \(when): \(r.text)")
    }

    func remove(_ r: Reminder) {
        reminders.removeAll { $0.id == r.id }
        storeReminders()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [r.id])
        note("USUNIĘTE przypomnienie: \(r.text)")
    }

    private func storeReminders() {
        try? JSONEncoder().encode(reminders).write(to: remindersURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Powiadomienie wysyła system, a tu dochodzi głos w słuchawce.
    private func speakDue() {
        guard !speaking, pending == nil, let r = reminders.first, r.date <= Date() else { return }
        reminders.removeFirst()
        storeReminders()
        note("PRZYPOMINAM: \(r.text)")
        say("Przypomnienie: \(r.text)")
    }

    // MARK: Mowa

    private func say(_ text: String) {
        guard running else { return }
        speaking = true
        speakingSince = Date()
        endTask()
        let u = AVSpeechUtterance(string: text)
        u.voice = voice()
        synth.speak(u)
    }

    // MARK: Głos

    @Published var voices: [AVSpeechSynthesisVoice] = []
    @Published var voiceID = UserDefaults.standard.string(forKey: "glos") ?? "" {
        didSet { UserDefaults.standard.set(voiceID, forKey: "glos") }
    }

    func loadVoices() {
        voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "pl-PL" }.sorted { $0.quality.rawValue > $1.quality.rawValue }
    }

    static func label(_ v: AVSpeechSynthesisVoice) -> String {
        v.name + (v.quality == .premium ? " (premium)" : v.quality == .enhanced ? " (ulepszony)" : " (podstawowy)")
    }

    /// Wybrany głos, a bez wyboru najlepszy z pobranych.
    private func voice() -> AVSpeechSynthesisVoice? {
        voices.first { $0.identifier == voiceID } ?? voices.first ?? AVSpeechSynthesisVoice(language: "pl-PL")
    }

    func sample() {
        let text = "Przysiad, 120 na 5. Seria druga."
        if running { say(text); return }
        try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
        try? session.setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = voice()
        synth.stopSpeaking(at: .immediate)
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
        // Po zerwaniu dźwięku system nie zawsze zgłasza koniec mówienia, a wtedy aplikacja zostałaby głucha.
        if speaking, now.timeIntervalSince(speakingSince) > 20 {
            note("mowa utknęła, wracam do słuchania")
            synth.stopSpeaking(at: .immediate)
            speaking = false
        }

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

        let age = now.timeIntervalSince(taskStart)
        // Nowe rozpoznawanie tylko w ciszy, żeby nie przeciąć hasła w połowie.
        if !speaking, pending == nil, task == nil || age > 90 || (age > 50 && now.timeIntervalSince(heardAt) > 1.5) { newTask() }
        speakDue()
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

    private static func date(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: s)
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
