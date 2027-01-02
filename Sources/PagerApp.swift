import SwiftUI

@main
struct PagerApp: App {
    @StateObject private var listener = Listener()
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(listener) }
    }
}

struct ContentView: View {
    @EnvironmentObject var l: Listener
    @State private var copied = false
    @State private var pasted: Paste?
    @State private var pasteInfo = ""
    @State private var entry = ""
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(l.running ? "Zatrzymaj" : "Słuchaj") { l.running ? l.stop() : l.start() }
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                Section("Teraz") {
                    LabeledContent("Mikrofon", value: l.input)
                    LabeledContent("Głośność", value: l.running ? "\(Int(l.level)) dB" : "–")
                    if let s = l.startedAt {
                        LabeledContent("Słucha od") { Text(s, style: .relative) }
                    }
                    if !l.heard.isEmpty { Text(l.heard).foregroundStyle(.secondary).lineLimit(3) }
                    if !l.missed.isEmpty { LabeledContent("Nie zrozumiałem", value: l.missed) }
                }
                Section("Zapisane serie") {
                    if l.saved.isEmpty { Text("Powiedz: zapisz serię, przysiad, 120 na 5").foregroundStyle(.secondary) }
                    ForEach(Array(l.saved.suffix(10).reversed().enumerated()), id: \.offset) { row in
                        Text(row.element).contextMenu {
                            ForEach(l.options(row.element), id: \.id) { e in Button("To było: " + e.name) { l.move(row.element, to: e.id) } }
                        }
                    }
                    Button("Wklej trening") {
                        let p = l.readPaste(UIPasteboard.general.string ?? "")
                        if p.sets.isEmpty { pasteInfo = "W schowku nie ma serii." } else { pasteInfo = ""; pasted = p }
                    }
                    if !pasteInfo.isEmpty { Text(pasteInfo).foregroundStyle(.secondary) }
                    if !l.today.isEmpty {
                        Button(copied ? "Skopiowane" : "Kopiuj dzisiejsze serie") { UIPasteboard.general.string = l.today; copied = true }
                    }
                    if !l.saved.isEmpty { Button("Cofnij ostatnią", role: .destructive) { l.undo() } }
                }
                .onChange(of: l.saved.count) { copied = false }
                .alert(l.todayCount == 0 ? "Zapisać trening?" : "Zastąpić dzisiejsze serie (\(l.todayCount))?", isPresented: Binding(get: { pasted != nil }, set: { if !$0 { pasted = nil } }), presenting: pasted) { p in
                    Button("Zapisz \(p.sets.count)") { pasteInfo = l.storePaste(p) }
                    Button("Anuluj", role: .cancel) {}
                } message: { Text($0.preview) }
                Section {
                    if l.board.items.isEmpty { Text("Czeka na listę rzeczy").foregroundStyle(.secondary) }
                    ForEach(l.board.items) { i in
                        Toggle(i.name, isOn: Binding(get: { l.board.done(Date()).contains(i.id) }, set: { l.mark([i.id], $0) }))
                    }
                    LabeledContent("Widget", value: l.boardLink)
                } header: { Text("Tablica dnia") } footer: { Text("Powiedz: Pager, i nazwa rzeczy, zrobione.") }
                Section {
                    TextField("Np. kupić ryż albo dentysta w piątek o 15", text: $entry).onSubmit { l.addToLista(entry); entry = "" }
                    ForEach(l.lista.open() + l.lista.dates(Date())) { i in
                        Button { l.toggleLista(i.id) } label: {
                            LabeledContent { if let d = i.date { Text(d, format: i.timed ? .dateTime.day().month().hour().minute() : .dateTime.day().month()) } } label: { Label(i.text, systemImage: "circle").foregroundStyle(.primary) }
                        }.swipeActions { Button("Usuń", role: .destructive) { l.dropLista(i.id) } }
                    }
                } header: { Text("Lista") } footer: { Text("Powiedz: Pager, zapisz, i co. Albo: Pager, nazwa, zrobione.") }
                BrainSection(brain: l.brain)
                Section("Przypomnienia") {
                    if l.reminders.isEmpty { Text("Powiedz: Pager, przypominaj codziennie o 17 o spacerze").foregroundStyle(.secondary) }
                    ForEach(l.reminders) { r in LabeledContent(r.text) { if let d = r.days { Text(Repeat.say(d, [r.minute ?? 0])) } else { Text(r.date, format: .dateTime.day().month().hour().minute()) } } }
                        .onDelete { $0.map { l.reminders[$0] }.forEach(l.remove) }
                }
                Section {
                    Picker("Głos", selection: $l.voiceID) {
                        Text("Pager").tag(Listener.own)
                        Text("Najlepszy systemowy").tag("")
                        ForEach(l.voices, id: \.identifier) { Text(Listener.label($0)).tag($0.identifier) }
                    }
                    Button("Posłuchaj") { l.sample() }
                } header: { Text("Głos") } footer: {
                    Text("Głos „Pager” działa w telefonie bez internetu. Polski głos Piper „jarvis_wg_glos” (licencja MIT).")
                }
                BandSection(band: l.band)
                BackupSection()
                SyncSection(sync: l.sync)
                Section {
                    if l.learning {
                        Text(l.prompt).font(.title2.bold())
                        Button("Przerwij", role: .destructive) { l.endLesson() }
                    } else {
                        ForEach(Listener.lessons.indices, id: \.self) { i in
                            let x = Listener.lessons[i]
                            Button { l.learn(i) } label: { LabeledContent(x.title, value: "\(l.samples[x.folder] ?? 0)") }.disabled(!l.running)
                        }
                        if l.samples.values.contains(where: { $0 > 0 }) { Button("Usuń nagrania", role: .destructive) { l.deleteSamples() } }
                    }
                } header: { Text("Nauka hasła") } footer: {
                    Text("Stuknięcie nagrywa 10 próbek po 2,5 sekundy. Tylko wtedy dźwięk jest zapisywany, w folderze „nagrania” na telefonie.")
                }
                Section("Dziennik") {
                    if let e = BoardStore.expires { LabeledContent("Podpis działa do") { Text(e, format: .dateTime.day().month().hour().minute()) } }
                    ShareLink("Wyślij dziennik", item: l.logURL)
                    ShareLink("Wyślij serie", item: l.setsURL)
                    if !l.log.isEmpty { Button("Wyczyść dziennik", role: .destructive) { l.clearLog() } }
                    ForEach(Array(l.log.suffix(30).reversed().enumerated()), id: \.offset) { Text($0.element).font(.caption.monospaced()) }
                }
            }
            .navigationTitle("Pager")
            .onChange(of: phase) { if phase == .active { l.loadVoices(); l.loadBoard(); l.syncGym(); l.loadLista(); l.wrist(); l.watchSignature(); l.backup() } }
        }
    }
}

struct BrainSection: View {
    @ObservedObject var brain: Brain
    @EnvironmentObject var l: Listener
    @State private var text = ""

    var body: some View {
        Section {
            switch brain.state {
            case .none: Button("Pobierz Bielika (1,7 GB, przez Wi-Fi)") { brain.download() }
            case .downloading(let p):
                ProgressView(value: p) { Text("Pobieram: \(Int(p * 100))%") }
                Button("Przerwij", role: .destructive) { brain.cancel() }
            case .failed(let why):
                Text("Nie udało się: \(why)").foregroundStyle(.secondary)
                Button("Spróbuj jeszcze raz") { brain.download() }
            case .ready:
                TextField("Zapytaj, np. ile ostatnio na skosie?", text: $text).onSubmit(send)
                Button("Zapytaj", action: send).disabled(text.isEmpty)
            }
            if !l.lastAnswer.isEmpty { Text(l.lastAnswer) }
            if brain.state == .ready { Button("Usuń Bielika", role: .destructive) { brain.delete() } }
        } header: { Text("Bielik") } footer: {
            Text("Powiedz: Pager, ile ostatnio na skosie? Działa w telefonie. Bielik 1.5B v3 od SpeakLeash, licencja Apache 2.0.")
        }
    }

    private func send() {
        guard !text.isEmpty else { return }
        l.question(text)
        text = ""
    }
}

struct SyncSection: View {
    @ObservedObject var sync: Sync
    @State private var key = ""

    var body: some View {
        Section {
            LabeledContent("Wysyłanie", value: sync.status)
            if sync.hasKey {
                Button("Usuń klucz", role: .destructive) { sync.setKey("") }
            } else {
                SecureField("Wklej klucz GitHub", text: $key)
                Button("Włącz") { sync.setKey(key); key = "" }.disabled(key.isEmpty)
            }
        } header: { Text("Widżet Trening") } footer: {
            Text("Publicznie trafiają tylko: dzień, kod ćwiczenia, kilogramy i powtórzenia.")
        }
    }
}
