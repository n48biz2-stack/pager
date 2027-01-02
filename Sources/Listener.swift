import AVFoundation
import Speech
import WidgetKit
import UserNotifications

/// Słucha bez przerwy przez słuchawkę, łapie "zapisz serię", "cofnij serię" i "Pager, przypomnij", zapisuje i odpowiada głosem.
/// Każde zdarzenie trafia do pliku pager-log.txt, żeby było widać, kiedy i dlaczego przestał słuchać.
struct Reminder: Codable, Identifiable { let id: String; let date: Date; let text: String; var pulses: Int? = nil
    var days: [Int]? = nil, minute: Int? = nil   // tylko powtarzane: dni tygodnia i pora w minutach od północy
    /// Powtarzane przechodzi na następny termin, zwykłe się kończy.
    func next(_ now: Date) -> Reminder? {
        guard let days, let minute, let d = Repeat.next(days, minute, after: now) else { return nil }
        return Reminder(id: id, date: d, text: text, pulses: pulses, days: days, minute: minute)
    }
}

final class Listener: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var running = false
    @Published var input = "brak"
    @Published var level: Float = -120
    @Published var heard = ""
    @Published var missed = ""           // ostatnia niezrozumiana seria, tylko na ekranie i tylko w pamięci
    @Published var saved: [String] = []
    @Published var reminders: [Reminder] = []
    @Published var board = Board()
    @Published var boardLink = ""
    @Published var lista = Lista()
    @Published var log: [String] = []
    @Published var startedAt: Date?

    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let logURL = Listener.docs.appendingPathComponent("pager-log.txt")
    let setsURL = Listener.docs.appendingPathComponent("serie.txt")

    let sync = Sync()
    let brain = Brain()
    let band = Band()
    private var restAt: Date?            // koniec przerwy między seriami
    private let remindersURL = Listener.docs.appendingPathComponent("przypomnienia.json")
    private let session = AVAudioSession.sharedInstance()
    private let synth = AVSpeechSynthesizer()
    private let pager = Voice()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pl-PL"))
    private var engine = AVAudioEngine()
    private var task: SFSpeechRecognitionTask?
    private var taskStart = Date()
    private var generation = 0
    private var timer: Timer?
    private var pending: (Command, String)?
    // Dopytywanie: przez kilka sekund po pytaniu odpowiedź nie wymaga hasła.
    private var asking: (before: String, round: Int, until: Date)?
    private var answering = false
    // Pytanie do Bielika: `thinking` trwa, dopóki nie ma odpowiedzi.
    private var thinking = false
    private var questionID = 0
    private var wantsQuestion: Date?     // po „Pager… słucham cię" następne zdanie jest pytaniem
    @Published var lastAnswer = ""       // tylko na ekranie i tylko w pamięci
    private var heardAt = Date()
    private var lastText = 0             // tylko skrót tekstu, żeby poznać, że coś się zmieniło
    @Published var learning = false
    @Published var prompt = ""
    @Published var samples: [String: Int] = [:]
    private var lesson: Task<Void, Never>?
    private var speakingSince = Date()
    private var failures = 0
    private var pendingSince = Date()
    private var pendingChanged = Date()
    private var speaking = false
    private var lastMinute = Date()
    private var retryAt: Date?
    private var silentWarned = false
    private var localWarned = false

    // Dzielone z wątkiem audio, zawsze pod blokadą.
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var peak: Float = -120
    private var minutePeak: Float = -120
    private var lastBuffer = Date()
    private var lastSound = Date()
    private var tail: [AVAudioPCMBuffer] = []   // ostatnie 1,5 s dźwięku, tylko w pamięci
    private var sampleURL: URL?
    private var sampleFile: AVAudioFile?

    // Dla przycisku czynności: aplikacja może dopiero wstawać, gdy został wciśnięty.
    static weak var current: Listener?
    static var pressed = false

    private var leaving = false   // mówi „nie słucham” i zaraz się wyłączy

    /// Włącza albo wyłącza słuchanie.
    func press() {
        guard running else { start(); return }
        guard !leaving else { return }
        dropQuestion()
        pending = nil
        asking = nil
        answering = false
        wantsQuestion = nil
        leaving = true
        say(.bye)
    }

    override init() {
        super.init()
        Self.current = self
        if Self.pressed { Self.pressed = false; DispatchQueue.main.async { self.start() } }
        synth.delegate = self
        pager.note = { [weak self] in self?.note($0) }
        pager.started = { [weak self] in self?.speakingSince = Date() }
        pager.done = { [weak self] in self?.spoken() }
        pager.failed = { [weak self] in self?.systemSay($0) }
        pager.load()
        sync.note = { [weak self] in self?.note($0) }
        brain.note = { [weak self] in self?.note($0) }
        band.note = { [weak self] in self?.note($0) }
        band.tapped = { [weak self] in self?.bandTap() }
        band.fired = { [weak self] in self?.wrist() }
        band.open()
        loadVoices()
        countSamples()
        loadBoard()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.sync.tick(self.saved)
            self.checkRest()
        }
        saved = Self.lines(setsURL)
        syncGym()
        defer { loadLista(); loaded = true; wrist(); watchSignature(); trimLog() }   // po przypomnieniach, bo je dopisuje
        if let d = try? Data(contentsOf: remindersURL), let r = try? JSONDecoder().decode([Reminder].self, from: d) { let now = Date(); reminders = r.compactMap { $0.date > now ? $0 : $0.next(now) }.sorted { $0.date < $1.date } }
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
        brain.warm()
        // Powtarzane, które minęły, gdy Pager nie słuchał, przypomniał już telefon.
        let now = Date()
        if reminders.contains(where: { $0.days != nil && $0.date <= now }) {
            reminders = reminders.compactMap { $0.days != nil && $0.date <= now ? $0.next(now) : $0 }.sorted { $0.date < $1.date }
            storeReminders()
        }
        running = true
        startedAt = Date()
        lastMinute = Date()
        note("START, rozpoznawanie na telefonie: \(recognizer?.supportsOnDeviceRecognition == true ? "tak" : "nie")")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        restart("start")
        say(.start)
    }

    // MARK: Podpis i dziennik

    private var loaded = false

    /// Darmowy podpis działa tydzień. Dwa dni i dzień przed końcem przypomina o tym telefon.
    func watchSignature() {
        guard let end = BoardStore.expires else { return }
        let center = UNUserNotificationCenter.current(), c = Calendar.current
        center.removePendingNotificationRequests(withIdentifiers: ["podpis-1", "podpis-2"])
        for k in 1...2 {
            guard let day = c.date(byAdding: .day, value: -k, to: end), let at = c.date(bySettingHour: 12, minute: 0, second: 0, of: day), at > Date(), at < end else { continue }
            let n = UNMutableNotificationContent()
            n.title = "Odnów Pagera"
            n.body = "Przestanie się otwierać " + Lista.say(end, true, at) + ". Wgraj go ponownie z komputera, bez usuwania."
            n.sound = .default
            center.add(UNNotificationRequest(identifier: "podpis-\(k)", content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: at.timeIntervalSinceNow, repeats: false)))
        }
    }

    /// Dziennik trzyma dwa tygodnie, starsze wiersze odpadają.
    private func trimLog() {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: logURL.path))?[.size] as? Int, size > 200_000 else { return }
        let from = Self.stamp(Date().addingTimeInterval(-14 * 86400)), all = Self.lines(logURL), fresh = all.filter { $0.prefix(19) >= from }
        guard fresh.count < all.count else { return }
        try? Data(fresh.map { $0 + "\n" }.joined().utf8).write(to: logURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Kopia zapasowa

    @Published var backupState = Backup.folder == nil ? "nie ma jeszcze folderu" : Backup.lastDate.map { "z " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "jeszcze nie zrobiona"

    func backupTo(_ u: URL) { if Backup.choose(u) { backup(force: true) } else { backupState = "tego folderu nie da się użyć" } }

    func backup(force: Bool = false) {
        guard loaded, Backup.folder != nil, force || Backup.lastDate.map({ !Calendar.current.isDateInToday($0) }) ?? true else { return }
        guard !saved.isEmpty || !lista.items.isEmpty || !board.items.isEmpty else { return }   // pustym stanem nie zastępuję dobrej kopii
        let b = Backup(sets: saved, lista: lista, board: board, reminders: reminders, wrist: UserDefaults.standard.dictionary(forKey: "naReke") as? [String: Bool],
                       spec: try? Data(contentsOf: Self.docs.appendingPathComponent("trening.json")))
        do { try b.save(); backupState = "z " + b.made.formatted(date: .abbreviated, time: .shortened); note("KOPIA zrobiona") }
        catch { backupState = "nie udała się: " + error.localizedDescription; note("BŁĄD kopii: \(error.localizedDescription)") }
    }

    func restore(_ b: Backup) {
        reminders.forEach(remove)
        saved = b.sets
        _ = writeSets()
        if let d = b.spec { try? d.write(to: Self.docs.appendingPathComponent("trening.json"), options: .atomic) }
        if let w = b.wrist { UserDefaults.standard.set(w, forKey: "naReke") }
        if let x = b.board { store(x) }
        if let x = b.lista { storeLista(x) }
        let now = Date()
        for r in (b.reminders ?? []).compactMap({ $0.date > now ? $0 : $0.next(now) }) { addReminder(r) }
        syncGym()
        backupState = "przywrócona z " + b.made.formatted(date: .abbreviated, time: .shortened)
        note("PRZYWRÓCONE z kopii: serii \(b.sets.count)")
    }

    // MARK: Przypomnienia na ręce

    /// Rano nie wiadomo, o której wstanie, więc rzeczy przed 10 domyślnie nie wibrują.
    func onWrist(_ i: Board.Item) -> Bool { (UserDefaults.standard.dictionary(forKey: "naReke") as? [String: Bool])?[i.id] ?? (i.hour >= 10) }
    func setOnWrist(_ i: Board.Item, _ on: Bool) {
        var d = UserDefaults.standard.dictionary(forKey: "naReke") as? [String: Bool] ?? [:]
        d[i.id] = on
        UserDefaults.standard.set(d, forKey: "naReke")
        objectWillChange.send()
        wrist()
    }

    /// Układa najbliższe przypomnienia dla opaski. Ten sam zestaw zawsze daje ten sam plan, więc można to wołać często.
    func wrist() {
        guard loaded, band.on else { return }
        let now = Date(), daily = board.daily(now, days: 3) { self.onWrist($0) }
        let terms = Set(lista.items.filter { i in i.date != nil && reminders.contains { $0.id == i.id && $0.date < i.date! } }.map(\.id))
        var coming: [(Reminder, Date)] = []
        for r in reminders {
            if let days = r.days { for at in Repeat.upcoming(days, r.minute ?? 0, now) { coming.append((r, at)) } }
            else if r.date > now { coming.append((r, r.date)) }
        }
        band.plan(coming.map { r, date in
                      let at = UInt32(date.timeIntervalSince1970)
                      return r.pulses.map { BandPlan.Want(at: at, pulses: $0) } ?? BandPlan.Want(at: at, term: terms.contains(r.id))
                  }
                  + daily.map { BandPlan.Want(at: UInt32($0.at.timeIntervalSince1970), term: false) })
        // Opaska nie powie, o co chodzi, więc na ekranie czeka cicha podpowiedź.
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0..<6).map { "dzien-\($0)" })
        for (k, d) in daily.prefix(6).enumerated() {
            let c = UNMutableNotificationContent()
            c.title = "Pager"
            c.body = d.names.joined(separator: ", ")
            center.add(UNNotificationRequest(identifier: "dzien-\(k)", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, d.at.timeIntervalSinceNow), repeats: false)))
        }
    }

    // MARK: Trening z opaską

    /// Ważny godzinę od ostatniej serii, żeby przypadkowe stuknięcie wieczorem niczego nie zapisało.
    @Published private(set) var trainingUntil = UserDefaults.standard.object(forKey: "treningDo") as? Date { didSet { UserDefaults.standard.set(trainingUntil, forKey: "treningDo") } }
    var training: Bool { trainingUntil.map { $0 > Date() } ?? false }
    private var tapSaved: (line: String, at: Date)?

    func train(_ on: Bool) {
        trainingUntil = on ? Date().addingTimeInterval(3600) : nil
        tapSaved = nil
        if !on { endRest() }
        note(on ? "TRENING: stuknięcie zapisuje serię" : "TRENING: koniec")
        band.buzz(on ? .double : .long)
    }

    private var gymNow: GymNow { GymNow(gym, Vault.read("trening-widget", GymInbox.self) ?? GymInbox(), Date()) }
    private func next() -> String? {
        let n = gymNow
        guard !n.finished, let r = n.row, let e = Plan.find(r.id) else { return nil }
        return Phrases.set(Plan.spoken(e), kg: n.value.kg, reps: n.value.reps)
    }

    /// Zapisuje to, co widget pokazuje przy „Zapisz". Drugie takie stuknięcie w ciągu 10 sekund cofa.
    private func tapSet() {
        syncGym()
        if let t = tapSaved, Date().timeIntervalSince(t.at) < 10, saved.last == t.line {
            tapSaved = nil
            endRest()
            band.buzz(.long)
            undo()
            return
        }
        var n = gymNow
        guard !n.finished, let r = n.row, let e = Plan.find(r.id) else {
            band.buzz(.long)
            if !speaking { tell(["Wszystkie serie zrobione."]) }
            return
        }
        let v = n.value
        n.act("save", "", 0, Date(), key: UUID().uuidString)
        Vault.write("trening-widget", n.box)
        syncGym()
        guard let line = saved.last(where: { parts($0).count == 4 && parts($0)[1] == e.id }) else { return }
        tapSaved = (line, Date())
        band.buzz(.double)
        startRest(e.id)
        guard running, !speaking, !thinking, !learning else { return }
        pending = nil
        let after = gymNow.row?.id == e.id ? nil : next()
        say(.saved, [(Phrases.set(Plan.spoken(e), kg: v.kg, reps: v.reps), true)] + (after.map { [("Następne. " + $0, true)] } ?? []))
    }

    /// Po przerwie wibruje opaska. Gdy system uśpił Pagera, zostaje zwykłe powiadomienie w telefonie.
    private func startRest(_ id: String) {
        endRest()
        if training { trainingUntil = Date().addingTimeInterval(3600) }
        guard let s = opis[id].flatMap({ BandWire.rest($0.rest) }) else { return }
        restAt = Date().addingTimeInterval(s)
        guard band.on else { return }
        let c = UNMutableNotificationContent()
        c.title = "Przerwa minęła"
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "przerwa", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: s + 4, repeats: false)))
    }
    private func endRest() {
        restAt = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["przerwa"])
    }
    private func checkRest() {
        guard let r = restAt, Date() >= r else { return }
        // Po przebudzeniu z uśpienia jest już za późno na wibrację, bo powiadomienie zdążyło przyjść.
        if Date().timeIntervalSince(r) < 4, band.ready { endRest(); band.buzz(.long) } else { restAt = nil }
    }

    /// Dwa stuknięcia w opaskę znaczą to samo, co „Pager": następne zdanie jest do niego. Krótka wibracja mówi, że czeka.
    private func bandTap() {
        if training { tapSet(); return }
        guard running, !leaving, !speaking, !thinking, !learning, pending == nil else { return }
        asking = nil
        answering = false
        band.buzz(.tap)
        newTask()
        wantsQuestion = Date().addingTimeInterval(8)
    }

    func stop() {
        lesson?.cancel()
        endLesson()
        running = false
        leaving = false
        startedAt = nil
        timer?.invalidate()
        timer = nil
        pager.stop()
        synth.stopSpeaking(at: .immediate)
        speaking = false
        asking = nil
        answering = false
        dropQuestion()
        lastAnswer = ""
        missed = ""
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
            if !speaking, !learning, !thinking { newTask() }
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
        // Zapis dźwięku istnieje tylko podczas nauki hasła, po stuknięciu przycisku.
        if let url = sampleURL {
            if sampleFile == nil {
                let f = buffer.format
                sampleFile = try? AVAudioFile(forWriting: url, settings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: f.sampleRate, AVNumberOfChannelsKey: f.channelCount,
                    AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                ], commonFormat: f.commonFormat, interleaved: f.isInterleaved)
            }
            try? sampleFile?.write(from: buffer)
        } else if let copy = Self.copy(buffer) {
            tail.append(copy)
            var kept = tail.reduce(0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
            while kept > 1.5, let first = tail.first { kept -= Double(first.frameLength) / first.format.sampleRate; tail.removeFirst() }
        }
        lock.unlock()
        current?.append(buffer)
    }

    private static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let c = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength), let from = b.floatChannelData, let to = c.floatChannelData else { return nil }
        c.frameLength = b.frameLength
        let n = b.format.isInterleaved ? 1 : Int(b.format.channelCount), size = Int(b.frameLength) * (b.format.isInterleaved ? Int(b.format.channelCount) : 1)
        for i in 0..<n { to[i].update(from: from[i], count: size) }
        return c
    }

    private func updateInput() {
        input = session.currentRoute.inputs.first.map { "\($0.portName) [\($0.portType.rawValue)]" } ?? "brak"
    }

    // MARK: Rozpoznawanie

    /// Nowe rozpoznawanie wyrzuca cały dotychczasowy tekst. Końcówka dźwięku przechodzi dalej,
    /// żeby nie przepadł początek hasła powiedzianego w chwili wymiany.
    private func newTask(keepTail: Bool = false) {
        endTask()
        lastText = 0
        if !localWarned { heard = "" }
        guard running, let recognizer, recognizer.isAvailable else { return }
        // Dźwięk nie może wyjść z telefonu, więc bez polskiego rozpoznawania na miejscu Pager nie słucha.
        guard recognizer.supportsOnDeviceRecognition else {
            if !localWarned { localWarned = true; note("BŁĄD: telefon nie ma polskiego rozpoznawania u siebie, nie słucham"); heard = "Brak polskiego rozpoznawania w telefonie. Włącz dyktowanie po polsku w Ustawieniach." }
            return
        }
        localWarned = false
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.requiresOnDeviceRecognition = true
        r.contextualStrings = ["zapisz serię", "cofnij serię", "Pager, przypomnij", "Pager, ile ostatnio", "OHP"] + Plan.hints
        lock.lock()
        if keepTail { tail.forEach(r.append) }
        tail = []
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
        let hash = text.hashValue
        if hash != lastText { heardAt = Date(); lastText = hash }
        let command = Parser.command(in: text)
        if command != nil, answering || asking != nil { asking = nil; answering = false; pending = nil }
        if command == nil, let a = asking, !answering, Date() < a.until, !text.isEmpty { answering = true }
        if command != nil { wantsQuestion = nil }
        let free = command == nil && !answering && !text.isEmpty && (wantsQuestion.map { Date() < $0 } ?? false || (pending?.0 == .ask && wantsQuestion != nil))
        guard let found = command ?? (answering ? (.set, text) : free ? (.ask, text) : nil) else { return }
        heard = found.1   // na ekran idzie tylko to, co padło po haśle
        if pending == nil {
            pendingSince = Date()
            note(answering ? "ODPOWIEDŹ na pytanie…" : "HASŁO usłyszane: \(found.0.rawValue)…")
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
        if command == .ask {
            if text.isEmpty {
                guard quiet > 1 else { return }
                pending = nil
                wantsQuestion = .distantPast   // czas liczy się od końca „słucham cię"
                say(.question)
            } else {
                // Na pytanie o serie odpowiedź już jest, więc wystarczy krótka cisza.
                var ready = false
                if Gym.mode(Parser.tokens(text).map(\.norm)) != nil { ready = true }
                else if Parser.vibration(Parser.tokens(text)) != nil || Repeat.parse(text, Date()) != nil { guard quiet > 1.8 else { return } }
                else if board.said(Parser.tokens(text).map(\.norm), Date()) != nil { ready = true }
                else if let s = lista.said(text, Date()) {
                    if case .add = s { guard quiet > 1.8 else { return } } else { ready = true }   // przy zapisywaniu często ktoś jeszcze dopowiada
                }
                else if case .say = Talk.plan(text, lines: saved, preference: preference(), now: Date()) { ready = true }
                guard quiet > (ready ? 0.7 : 1.2) else { return }
                pending = nil
                wantsQuestion = nil
                question(text)
            }
            return
        }
        if text.isEmpty {
            guard Date().timeIntervalSince(pendingSince) > 8 else { return }
            pending = nil
            if command == .set { ask(.noSet, before: "", round: 1) } else { say(.noReminder) }
            return
        }
        // Gdy wpis jest jeszcze niepełny, czekamy dłużej: ktoś się zastanawia nad liczbą.
        guard quiet > 1.8 else { return }
        if command == .set {
            let patient = quiet > 3, before = answering ? asking?.before ?? "" : ""
            let entry = answering
                ? Parser.answer(text, to: before, preference: preference(), recent: recent()?.id, patient: patient, usual: usual)
                : Parser.set(text, preference: preference(), recent: recent()?.id, patient: patient, usual: usual)
            guard entry != nil || patient else { return }
            let round = answering ? asking?.round ?? 1 : 0
            pending = nil
            asking = nil
            answering = false
            save(entry, before.isEmpty ? text : before + " " + text, round)
        } else {
            if repeating("przypomnij " + text) { pending = nil; return }
            let entry = Parser.reminder(text, now: Date())
            guard entry != nil || quiet > 4 else { return }
            pending = nil
            remind(entry, text)
        }
    }

    // MARK: Pytania do Bielika

    /// Wołane głosem albo z ekranu. Treści pytania i odpowiedzi nie trafiają do dziennika.
    func question(_ text: String) {
        note("PYTANIE (treści nie zapisuję)")
        if let on = Gym.mode(Parser.tokens(text).map(\.norm)) {
            syncGym()
            train(on)
            tell(on ? ["Zaczynamy."] + (next().map { [$0] } ?? []) : ["Koniec treningu."])
            return
        }
        if fixLast(text) || repeating(text) || vibrate(text) { return }
        loadBoard()
        if let said = board.said(Parser.tokens(text).map(\.norm), Date()) {
            if case .mark(let ids, let on) = said { mark(ids, on) }
            tell([board.answer(said, Date())])
            return
        }
        loadLista()
        if let said = lista.said(text, Date()) {
            let answer = lista.answer(said, Date())   // przed zmianą, bo usuniętej rzeczy już nie nazwie
            tell([apply(said) ? answer : "Uwaga, nie udało mi się tego zapisać."])
            return
        }
        switch Talk.plan(text, lines: saved, preference: preference(), now: Date()) {
        case .say(let s): tell([s])
        case .model(let prompt):
            guard brain.isReady else { lastAnswer = "Bielik nie jest jeszcze pobrany."; if running { say(.noBrain) }; return }
            questionID += 1
            let mine = questionID
            lastAnswer = "Myślę…"
            // Bez „chwila": cisza jest krótsza niż gadanie o tym, że się myśli.
            if running { thinking = true; speakingSince = Date(); endTask() }
            brain.answer(prompt) { [weak self] said in
                guard let self, mine == self.questionID else { return }
                self.dropQuestion()
                var out = Array(Talk.clean(said ?? "").prefix(1))
                // Liczba, której nie było w pytaniu, jest zmyślona.
                if !Talk.honest(out.joined(), facts: text) { self.note("Bielik zmyślił liczbę, nie mówię jej"); out = [] }
                self.tell(out.isEmpty ? [Phrases.pick(.dunno)] : out)
            }
        }
    }

    // MARK: Tablica dnia

    /// Listę rzeczy przynosi plik tablica.json w folderze aplikacji, odhaczenia są wspólne z widgetem.
    func loadBoard() {
        let s = BoardStore.load(), mirror = Self.docs.appendingPathComponent("tablica-kopia.json")
        if s.locked { return }
        if let d = s.broken { rescue(d, "tablica") }
        var b = s.board ?? (try? JSONDecoder().decode(Board.self, from: Data(contentsOf: mirror))) ?? Board()
        if let d = try? Data(contentsOf: Self.docs.appendingPathComponent("tablica.json")), let items = try? JSONDecoder().decode([Board.Item].self, from: d), items != b.items {
            b.items = items
            b.at = Date()
            store(b)
        } else if s.board == nil, !b.items.isEmpty { store(b) }
        if b != board { board = b }
        if let d = try? Data(contentsOf: Self.docs.appendingPathComponent("tablica-historia.json")), let old = try? JSONDecoder().decode([String: [String]].self, from: d), b.merge(old, Date()) { store(b) }
        let state = BoardStore.load()   // jeszcze raz, już po zapisie
        if state.text != boardLink { boardLink = state.text; note("Tablica: " + state.text); try? state.text.write(to: Self.docs.appendingPathComponent("tablica-stan.txt"), atomically: true, encoding: .utf8) }
    }

    // MARK: Lista

    private static let listaCopy = Listener.docs.appendingPathComponent("lista-kopia.json")
    private static let isoIn: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    /// Wspólna z widgetem. Pierwsze rzeczy przynosi plik lista.json z komputera, każda tylko raz.
    func loadLista() {
        var l: Lista
        switch Vault.look("lista", Lista.self) {
        case .value(let v): l = v
        case .locked: return   // chwilowo niedostępne, więc niczego nie zastępuję
        case .broken(let d): rescue(d, "lista"); fallthrough
        case .missing:
            let copy = try? Data(contentsOf: Self.listaCopy), old = copy.flatMap { try? JSONDecoder().decode(Lista.self, from: $0) }
            if old == nil, let copy { rescue(copy, "lista-kopia") }
            l = old ?? Lista()
        }
        let old = l
        if let d = try? Data(contentsOf: Self.docs.appendingPathComponent("lista.json")), let new = try? Self.isoIn.decode([Lista.Item].self, from: d) { l.merge(new).forEach(alarm) }
        l.clean(Date())
        if l != old { storeLista(l) } else if l != lista { lista = l }
        // Odhaczone w widgecie nie mają już o czym przypominać.
        for i in l.items where i.done != nil && reminders.contains(where: { $0.id == i.id }) { silence(i.id) }
    }

    /// Nieczytelny zapis zostaje w folderze aplikacji, żeby dało się go odzyskać.
    private func rescue(_ d: Data, _ name: String) {
        let u = Self.docs.appendingPathComponent("nieczytelne-\(name).json")
        guard (try? Data(contentsOf: u)) != d else { return }
        try? d.write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        note("UWAGA: nieczytelny zapis \(name), odłożony na bok")
    }

    @discardableResult private func storeLista(_ l: Lista) -> Bool {
        lista = l
        let ok = Vault.write("lista", l)
        defer { if !ok { note("BŁĄD: Lista niezapisana") } }
        try? JSONEncoder().encode(l).write(to: Self.listaCopy, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        WidgetCenter.shared.reloadTimelines(ofKind: "lista")
        return ok
    }

    /// Termin z godziną przypomina o sobie 30 minut wcześniej, całodniowy o 9:00.
    private func alarm(_ i: Lista.Item) {
        guard let d = i.date else { return }
        if let own = i.remind {   // „przypomnij o 17" wraca na 17, a nie pół godziny wcześniej
            if own > Date() { addReminder(Reminder(id: i.id, date: own, text: i.text, pulses: i.pulses)) }
            return
        }
        var at = i.timed ? d.addingTimeInterval(-1800) : Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: d)!
        if at <= Date(), i.timed { at = d }
        guard at > Date() else { return }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        addReminder(Reminder(id: i.id, date: at, text: i.text + (i.timed && at < d ? ", o " + f.string(from: d) : "")))
    }
    private func silence(_ id: String) { if let r = reminders.first(where: { $0.id == id }) { remove(r) } }

    /// Wpis wpisany palcem w aplikacji, rozumiany tak samo jak mówiony.
    func addToLista(_ text: String) { if repeating("zapisz " + text) || vibrate(text) { return }; if let s = lista.said("zapisz " + text, Date()) { _ = apply(s) } }
    func toggleLista(_ id: String) { loadLista(); _ = apply(lista.items.first { $0.id == id }?.done == nil ? .done(id) : .undo(id)) }
    func dropLista(_ id: String) { loadLista(); _ = apply(.drop(id)) }

    private func apply(_ s: Lista.Said) -> Bool {
        var l = lista
        switch s {
        case .add(let t, let d, let timed):
            let i = Lista.Item(id: UUID().uuidString, text: t, date: d, timed: timed)
            l.items.append(i)
            alarm(i)
        case .done(let id): l.toggle(id, Date()); silence(id)
        case .undo(let id): l.toggle(id, Date()); if let i = l.items.first(where: { $0.id == id }) { alarm(i) }
        case .restore(let id): l.restore(id); if let i = l.items.first(where: { $0.id == id }), i.done == nil { alarm(i) }
        case .drop(let id): l.remove(id); silence(id)
        default: return true
        }
        note("LISTA zmieniona (treści nie zapisuję)")
        return storeLista(l)
    }

    // MARK: Widget Trening

    private func writeSets() -> Bool {
        (try? Data(saved.map { $0 + "\n" }.joined().utf8).write(to: setsURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    /// Bierze serie wpisane w widgecie i oddaje mu świeży stan.
    func syncGym() {
        let box = Vault.read("trening-widget", GymInbox.self) ?? GymInbox(), new = box.puts.filter { p in !gymTaken.contains(p.key) }
        for p in new {
            guard let e = Plan.find(p.id) else { continue }
            saved.append("\(Self.stamp(p.at)) | \(e.id) | \(e.name) | \(Parser.show(p.num.kg)) x \(p.num.reps)")
        }
        if !new.isEmpty {
            saved.sort { $0.prefix(19) < $1.prefix(19) }
            guard writeSets() else { saved = Self.lines(setsURL); note("BŁĄD: serie z widgetu niezapisane, spróbuję później"); return }
            gymTaken = box.received(gymTaken + new.map(\.key))
            note("Z widgetu: serii \(new.count)")
            sync.changed()
        }
        let spec = (try? JSONDecoder().decode(Gym.Spec.self, from: Data(contentsOf: Self.docs.appendingPathComponent("trening.json")))) ?? Gym.Spec()
        let g = Export.gym(saved, spec, taken: gymTaken)
        if spec.info != opis, !spec.info.isEmpty { opis = spec.info; Vault.write("trening-opis", opis); gym = Gym() }
        guard g != gym else { return }
        gym = g
        Vault.write("trening", g)
        WidgetCenter.shared.reloadTimelines(ofKind: "trening")
    }
    private var gym = Gym()
    private var opis: [String: Gym.Info] = [:]
    private var gymTaken: [String] {
        get { UserDefaults.standard.stringArray(forKey: "serieZWidgetu") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "serieZWidgetu") }
    }

    private func store(_ b: Board) {
        board = b
        BoardStore.save(b)
        try? JSONEncoder().encode(b).write(to: Self.docs.appendingPathComponent("tablica-kopia.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        WidgetCenter.shared.reloadTimelines(ofKind: "tablica")
        wrist()
    }

    func mark(_ ids: [String], _ on: Bool) {
        loadBoard()   // w międzyczasie mógł coś odhaczyć widget
        var b = board
        b.mark(ids, on, Date())
        store(b)
    }

    private func tell(_ lines: [String]) {
        lastAnswer = lines.joined(separator: " ")
        if running { say(lines.map { (text: Phrases.spoken($0.replacingOccurrences(of: " kg", with: " kilo")), keep: false) }) }
    }

    private func dropQuestion() {
        questionID += 1
        thinking = false
        wantsQuestion = nil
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
        // Przed pierwszą serią liczy się trening wybrany dziś w widgecie.
        let box = Vault.read("trening-widget", GymInbox.self), picked = box.flatMap { $0.day == Board.day(Date()) ? $0.workout : nil }
        return Plan.preference(current: Date().timeIntervalSince(t) < 4 * 3600 ? e.workout : picked, last: e.workout)
    }

    /// Zwykły ciężar w każdym ćwiczeniu, żeby rozstrzygać nazwy, które pasują do dwóch.
    private var usual: [String: Double] {
        gym.rows.reduce(into: [:]) { if let kg = $1.days.last?.best.kg ?? $1.start { $0[$1.id] = kg } }
    }

    // MARK: Poprawianie serii

    private func entry(_ line: String) -> SetEntry? {
        let p = parts(line)
        guard p.count == 4, Plan.find(p[1]) != nil else { return nil }
        let n = p[3].components(separatedBy: " x ")
        guard n.count == 2, let kg = Double(n[0].replacingOccurrences(of: ",", with: ".")), let reps = Int(n[1]) else { return nil }
        return SetEntry(id: p[1], kg: kg, reps: reps)
    }

    /// Ćwiczenia, na które wiersz można przepisać jednym dotknięciem.
    func options(_ line: String) -> [Exercise] { entry(line).map { Plan.rivals($0.id) } ?? [] }

    /// Podmienia serię, zachowując jej godzinę.
    @discardableResult func replace(_ line: String, with new: SetEntry) -> Bool {
        guard let i = saved.lastIndex(of: line), let e = Plan.find(new.id) else { return false }
        saved[i] = "\(parts(line)[0]) | \(e.id) | \(e.name) | \(Parser.show(new.kg)) x \(new.reps)"
        guard writeSets() else { saved[i] = line; note("BŁĄD: poprawka niezapisana"); return false }
        note("POPRAWIONE: \(line) na \(saved[i])")
        tapSaved = nil
        sync.changed()
        syncGym()
        return true
    }
    func move(_ line: String, to id: String) { if let e = entry(line) { replace(line, with: SetEntry(id: id, kg: e.kg, reps: e.reps)) } }

    /// Wklejony trening. Wyniki „jak ostatnio" bierze z poprzedniego dnia, także z bliźniaczego ćwiczenia w drugim treningu.
    func readPaste(_ text: String) -> Paste {
        let today = Board.day(Date())
        return Paste.parse(text) { e in
            let same = Plan.all.filter { $0.name == e.name }.map(\.id)
            let old = self.saved.compactMap { l -> (String, SetEntry)? in
                guard let x = self.entry(l), same.contains(x.id), let t = Self.date(self.parts(l)[0]) else { return nil }
                let d = Board.day(t)
                return d < today ? (d, x) : nil
            }
            if let day = old.map(\.0).max() { return old.filter { $0.0 == day }.map(\.1) }
            let rows = self.gym.rows.filter { same.contains($0.id) }
            guard let b = rows.compactMap({ r in r.days.last { $0.day < today } }).max(by: { $0.day < $1.day })?.best else { return [] }
            return Array(repeating: SetEntry(id: e.id, kg: b.kg, reps: b.reps), count: rows.first { $0.id == e.id }?.sets ?? 1)
        }
    }

    private func isToday(_ line: String) -> Bool { Self.date(parts(line)[0]).map { Board.day($0) == Board.day(Date()) } ?? false }
    var todayCount: Int { saved.filter(isToday).count }

    /// Wklejony trening zastępuje wszystkie dzisiejsze serie, żeby nic się nie zdublowało.
    func storePaste(_ p: Paste) -> String {
        guard !p.sets.isEmpty else { return "Nie ma czego zapisać." }
        let before = saved, now = Date()
        saved.removeAll(where: isToday)
        for (i, s) in p.sets.enumerated() {
            saved.append("\(Self.stamp(now.addingTimeInterval(Double(i - p.sets.count)))) | \(s.id) | \(Plan.find(s.id)?.name ?? s.id) | \(Parser.show(s.kg)) x \(s.reps)")
        }
        guard writeSets() else { saved = before; note("BŁĄD: wklejony trening niezapisany"); return "Nie udało się zapisać." }
        tapSaved = nil
        note("WKLEJONE: serii \(p.sets.count)")
        sync.changed()
        syncGym()
        return "Zapisane, serii: \(p.sets.count)."
    }

    private func fixLast(_ text: String) -> Bool {
        guard let line = saved.last, let old = entry(line), let new = Parser.fix(text, last: old, preference: preference()), let e = Plan.find(new.id) else { return false }
        guard replace(line, with: new) else { tell(["Uwaga, nie udało mi się tego zapisać."]); return true }
        say(.saved, [("Poprawione. " + Phrases.set(Plan.spoken(e), kg: new.kg, reps: new.reps), true)])
        return true
    }

    private func ask(_ kind: Phrases.Kind, before: String, round: Int) {
        asking = (before, round, .distantPast)   // czas liczy się od końca pytania
        answering = false
        say(kind)
    }

    private func save(_ entry: SetEntry?, _ text: String, _ round: Int) {
        guard let entry, let e = Plan.find(entry.id) else {
            missed = text
            let m = Parser.missing(text, preference: preference(), recent: recent()?.id)
            note("NIEPEŁNA seria, brakuje: \(m.rawValue), liczb: \(Parser.numbers(Parser.tokens(text)).count) (treści nie zapisuję)")
            guard round < 2 else { say(.giveUp); return }
            let kind: Phrases.Kind = m == .name ? .which : m == .reps ? .reps : m == .numbers ? .numbers : .again
            ask(kind, before: m == .all ? "" : text, round: round + 1)
            return
        }
        missed = ""
        let amount = "\(Parser.show(entry.kg)) x \(entry.reps)"
        let line = "\(Self.stamp()) | \(e.id) | \(e.name) | \(amount)"
        guard Self.append(line, to: setsURL) else { note("BŁĄD: seria niezapisana"); say(.lost); return }
        saved.append(line)
        sync.changed()
        syncGym()
        let day = Self.stamp().prefix(10)
        let n = saved.filter { $0.hasPrefix(day) && parts($0).count == 4 && parts($0)[1] == e.id }.count
        note("ZAPISANE: \(e.name) \(amount), seria \(n)")
        startRest(e.id)
        say(.saved, [(Phrases.set(Plan.spoken(e), kg: entry.kg, reps: entry.reps), true)])
    }

    func undo() {
        guard let line = saved.last else { say(.nothing); return }
        saved.removeLast()
        _ = writeSets()
        note("COFNIĘTE: \(line)")
        sync.changed()
        syncGym()
        let p = parts(line)
        say(.undone, p.count == 4 ? [(Phrases.spoken("\(Plan.find(p[1]).map(Plan.spoken) ?? p[2]), \(p[3].replacingOccurrences(of: " x ", with: " na "))"), true)] : [])
    }

    /// Dzisiejsze serie do wklejenia w czacie.
    var today: String {
        let day = Self.stamp().prefix(10)
        return saved.filter { $0.hasPrefix(day) }.joined(separator: "\n")
    }

    // MARK: Przypomnienia

    private func remind(_ entry: ReminderEntry?, _ text: String) {
        guard let entry else {
            note("PRZYPOMNIENIE bez godziny (treści nie zapisuję)")
            say(.noTime)
            return
        }
        let r = Reminder(id: UUID().uuidString, date: entry.date, text: entry.text, pulses: entry.pulses)
        loadLista()
        var l = lista
        l.items.append(Lista.Item(id: r.id, text: entry.text.prefix(1).uppercased() + entry.text.dropFirst(), date: entry.date, timed: true, remind: entry.date, pulses: entry.pulses, quick: entry.date.timeIntervalSinceNow < 3 * 3600))   // widać je też w widgecie
        let kept = storeLista(l)
        addReminder(r)
        let when = Lista.say(r.date, true, Date())
        note("PRZYPOMNIENIE \(when)")
        var parts = [(Phrases.spoken(when), true), (Phrases.spoken(r.text), false)]
        if let n = entry.pulses { parts.append((band.on ? "Zawibruję " + Self.times[n - 1] + "." : "Opaska jest wyłączona, więc dam znać tylko w telefonie.", true)) }
        guard running else { return }
        if !kept { parts.append((Phrases.pick(.lost), true)) }
        say(.willRemind, parts)
    }
    private static let times = ["raz", "dwa razy", "trzy razy", "cztery razy", "pięć razy", "sześć razy"]

    /// „Zawibruj dwa razy o 17, żeby przypomnieć o praniu". Bez godziny i bez treści wibruje od razu.
    private func vibrate(_ text: String) -> Bool {
        guard let v = Parser.vibration(Parser.tokens(text)) else { return false }
        if let entry = Parser.reminder(text, now: Date()) { remind(entry, text) }
        else if v.rest.isEmpty {
            if band.ready { band.buzz(times: v.pulses ?? 1) } else { tell(["Opaska nie jest połączona."]) }
        } else { remind(nil, text) }
        return true
    }

    /// „Przypominaj codziennie o 17 o lekach", „usuń przypomnienie o lekach", „jakie mam przypomnienia".
    private func repeating(_ text: String) -> Bool {
        let w = Parser.tokens(text).map(\.norm), mine = reminders.filter { $0.days != nil }
        guard let first = w.first else { return false }
        let about = w.contains { $0.hasPrefix("przypom") }
        if about, ["usun", "skasuj", "wylacz", "przestan", "skresl"].contains(first) {
            func stem(_ s: String) -> String { String(s.prefix(max(4, s.count - 3))) }
            let said = w.dropFirst().filter { $0.count > 3 && !$0.hasPrefix("przypom") }
            let hit = mine.filter { r in Parser.tokens(r.text).map(\.norm).contains { x in x.count > 3 && said.contains { $0.hasPrefix(stem(x)) } } }
            guard !hit.isEmpty else { return false }   // jednorazowe są na Liście
            guard Set(hit.map(\.text)).count == 1 else { tell(["Pasuje więcej niż jedno przypomnienie. Powiedz dokładniej."]); return true }
            hit.forEach(remove)
            tell(["Usunięte, " + hit[0].text + "."])
            return true
        }
        if about, ["jakie", "co", "ile"].contains(first), !w.contains(where: { $0.hasPrefix("przypomnij") }) {
            guard !mine.isEmpty else { return false }
            tell(mine.prefix(5).map { $0.text + ", " + Repeat.say($0.days!, [$0.minute!]) + "." })
            return true
        }
        let asked = ["zapisz", "dodaj", "ustaw"].contains(first) || first.hasPrefix("przypom") || Parser.vibration(Parser.tokens(text)) != nil
        guard asked, let e = Repeat.parse(text, Date()) else { return false }
        if e.strange { tell(["Umiem codziennie albo w wybrane dni tygodnia."]); return true }
        guard !e.minutes.isEmpty else { remind(nil, text); return true }
        for m in e.minutes {
            guard let d = Repeat.next(e.days, m, after: Date()) else { continue }
            addReminder(Reminder(id: UUID().uuidString, date: d, text: e.text, pulses: e.pulses, days: e.days, minute: m))
        }
        note("PRZYPOMNIENIE powtarzane \(Repeat.say(e.days, e.minutes))")
        var out = [(Phrases.spoken(Repeat.say(e.days, e.minutes)), true), (Phrases.spoken(e.text), false)]
        if let n = e.pulses { out.append((band.on ? "Zawibruję " + Self.times[n - 1] + "." : "Opaska jest wyłączona, więc dam znać tylko w telefonie.", true)) }
        if running { say(.willRemind, out) }
        return true
    }

    /// Powtarzane pilnuje sam telefon, więc działa także przy wyłączonym Pagerze.
    private func schedule(_ r: Reminder) {
        guard let days = r.days, let minute = r.minute else { return }
        let c = UNMutableNotificationContent()
        c.title = "Pager"
        c.body = r.text
        c.sound = .default
        for d in days.count == 7 ? [0] : days {
            var at = DateComponents(hour: minute / 60, minute: minute % 60)
            if d > 0 { at.weekday = d }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: r.id + "-\(d)", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: true)))
        }
    }

    private func addReminder(_ r: Reminder) {
        reminders.append(r)
        reminders.sort { $0.date < $1.date }
        storeReminders()
        if r.days != nil { schedule(r); return }
        let c = UNMutableNotificationContent()
        c.title = "Pager"
        c.body = r.text
        c.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, r.date.timeIntervalSinceNow), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: r.id, content: c, trigger: trigger))
    }

    func remove(_ r: Reminder) {
        reminders.removeAll { $0.id == r.id }
        storeReminders()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [r.id] + (0...7).map { r.id + "-\($0)" })
        note("USUNIĘTE przypomnienie (treści nie zapisuję)")
    }

    private func storeReminders() {
        try? JSONEncoder().encode(reminders).write(to: remindersURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        wrist()
    }

    /// Powiadomienie wysyła system, a tu dochodzi głos w słuchawce.
    private func speakDue() {
        guard !speaking, !learning, !thinking, pending == nil, asking == nil, let r = reminders.first, r.date <= Date() else { return }
        reminders.removeFirst()
        if let n = r.next(Date()) { reminders.append(n); reminders.sort { $0.date < $1.date } }
        storeReminders()
        // Po kwadransie jest za późno na głos: rzecz czeka na Liście jako zaległa.
        guard Date().timeIntervalSince(r.date) < 900 else { note("PRZYPOMNIENIE minęło bez słuchania"); return }
        note("PRZYPOMINAM (treści nie zapisuję)")
        // Termin ma trzy impulsy, zwykłe przypomnienie dwa.
        // Jeśli przypomnienie siedzi w opasce, zawibrowała już sama.
        if band.holds(r.date) || band.justRang {} else if let n = r.pulses { band.buzz(times: n) } else { band.buzz(lista.items.contains { $0.id == r.id && ($0.date ?? r.date) > r.date } ? .triple : .double) }
        say(.remind, [(Phrases.spoken(r.text), false)])
    }

    // MARK: Nauka hasła. Nagrywa tylko po stuknięciu, do folderu „nagrania".

    static let lessons: [(folder: String, title: String, phrases: [String])] = [
        ("zapisz-serie", "Zapisz serię", ["zapisz serię"]),
        ("cofnij-serie", "Cofnij serię", ["cofnij serię"]),
        ("pager-przypomnij", "Pager, przypomnij", ["pager, przypomnij"]),
        ("podobne", "Podobne słowa", ["zapisz to", "napisz serię", "zapisz się", "ostatnia seria", "zapisał serię", "przypomnij mi", "cofnij to", "cała seria", "pager", "zapisz mi"]),
        ("tlo", "Zwykła mowa i tło", ["cokolwiek innego albo cisza"]),
    ]
    static let samplesURL = docs.appendingPathComponent("nagrania")

    func learn(_ index: Int) {
        guard running, !learning else { return }
        let l = Self.lessons[index], dir = Self.samplesURL.appendingPathComponent(l.folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        learning = true
        pending = nil
        dropQuestion()
        asking = nil
        answering = false
        endTask()
        note("NAUKA: \(l.title)")
        lesson = Task { @MainActor [weak self] in
            for i in 0..<10 {
                self?.prompt = "\(i + 1) z 10. Przygotuj się"
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.learning, !Task.isCancelled else { return }
                self.prompt = "Powiedz: \(l.phrases[i % l.phrases.count])"
                self.sample(to: dir.appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000)).wav"))
                try? await Task.sleep(for: .seconds(2.5))
                self.sample(to: nil)
            }
            self?.endLesson()
        }
    }

    func endLesson() {
        guard learning else { return }
        lesson?.cancel()
        sample(to: nil)
        learning = false
        prompt = ""
        countSamples()
    }

    func deleteSamples() {
        try? FileManager.default.removeItem(at: Self.samplesURL)
        countSamples()
        note("USUNIĘTE nagrania do nauki")
    }

    private func sample(to url: URL?) {
        lock.lock()
        sampleFile = nil   // zamyka poprzedni plik
        sampleURL = url
        lock.unlock()
    }

    private func countSamples() {
        for l in Self.lessons {
            samples[l.folder] = (try? FileManager.default.contentsOfDirectory(atPath: Self.samplesURL.appendingPathComponent(l.folder).path).count) ?? 0
        }
    }

    func clearLog() {
        try? FileManager.default.removeItem(at: logURL)
        log = []
    }

    // MARK: Mowa

    private func say(_ kind: Phrases.Kind, _ more: [(text: String, keep: Bool)] = []) {
        guard running else { return }
        say([(text: Phrases.pick(kind), keep: true)] + more)
    }

    private func say(_ sentences: [(text: String, keep: Bool)]) {
        speaking = true
        speakingSince = Date()
        endTask()
        synth.stopSpeaking(at: .immediate)
        if voiceID == Self.own, pager.ready { pager.say(sentences) } else { pager.stop(); systemSay(sentences.map(\.text).joined(separator: " ")) }
    }

    private func systemSay(_ text: String) {
        speakingSince = Date()
        let u = AVSpeechUtterance(string: text)
        u.voice = voice()
        synth.speak(u)
    }

    // MARK: Głos

    static let own = "pager"
    @Published var voices: [AVSpeechSynthesisVoice] = []
    @Published var voiceID = UserDefaults.standard.string(forKey: "glos2") ?? Listener.own {
        didSet { UserDefaults.standard.set(voiceID, forKey: "glos2") }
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
        if !running {
            try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try? session.setActive(true)
        }
        say(Phrases.sample.map { (text: $0, keep: true) })
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { spoken() }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {}
    private func spoken() {
        DispatchQueue.main.async {
            self.speaking = false
            if self.leaving { self.stop(); return }
            if self.thinking { return }   // Bielik jeszcze liczy, nasłuch wróci po odpowiedzi
            if self.wantsQuestion != nil { self.wantsQuestion = Date().addingTimeInterval(8) }
            if self.asking != nil { self.asking?.until = Date().addingTimeInterval(8) }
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
        if leaving {
            if now.timeIntervalSince(speakingSince) > 4 { stop() }
            return
        }
        finish()
        // Po zerwaniu dźwięku system nie zawsze zgłasza koniec mówienia, a wtedy aplikacja zostałaby głucha.
        if speaking, now.timeIntervalSince(speakingSince) > 20 {
            note("mowa utknęła, wracam do słuchania")
            pager.stop()
            synth.stopSpeaking(at: .immediate)
            speaking = false
            asking = nil
        }

        if thinking, !speaking, now.timeIntervalSince(speakingSince) > 25 {
            note("Bielik nie odpowiedział na czas")
            dropQuestion()
            say(.dunno)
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
        // Gdy coś usłyszał, tekst znika po 1,5 s ciszy, a przy ciągłej rozmowie najpóźniej po minucie.
        let quiet = now.timeIntervalSince(heardAt)
        if !speaking, !learning, !thinking, pending == nil {
            if task == nil { newTask() }
            else if (lastText != 0 && quiet > 1.5) || age > 60 || (age > 20 && quiet > 0.7) { newTask(keepTail: true) }
        }
        if let w = wantsQuestion, w != .distantPast, now > w, pending == nil { wantsQuestion = nil }
        if let a = asking, !answering, !speaking, a.until != .distantPast, now > a.until { asking = nil; note("bez odpowiedzi, wracam do hasła") }
        speakDue()
        checkRest()
        if now.timeIntervalSince(lastMinute) >= 60 {
            lastMinute = now
            lock.lock()
            let loudest = minutePeak
            minutePeak = -120
            lock.unlock()
            note("żyje, najgłośniej \(Int(loudest)) dB, \(input)")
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

    private static func stamp(_ when: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: when)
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

    @discardableResult private static func append(_ line: String, to url: URL) -> Bool {
        let data = Data((line + "\n").utf8)
        guard FileManager.default.fileExists(atPath: url.path) else {
            // Domyślna ochrona blokuje pliki przy zablokowanym ekranie, a tu zapisujemy właśnie wtedy.
            return (try? data.write(to: url, options: .completeFileProtectionUntilFirstUserAuthentication)) != nil
        }
        // Gdy pliku nie da się otworzyć, lepiej nie zapisać jednej linii, niż zastąpić nią całą historię.
        guard let h = try? FileHandle(forWritingTo: url) else { return false }
        defer { try? h.close() }
        return (try? h.seekToEnd()) != nil && (try? h.write(contentsOf: data)) != nil
    }
}
