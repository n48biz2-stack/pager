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
                }
                Section("Zapisane serie") {
                    if l.saved.isEmpty { Text("Powiedz: zapisz serię, przysiad, 120 na 5").foregroundStyle(.secondary) }
                    ForEach(Array(l.saved.suffix(10).reversed().enumerated()), id: \.offset) { Text($0.element) }
                    if !l.today.isEmpty {
                        Button(copied ? "Skopiowane" : "Kopiuj dzisiejsze serie") { UIPasteboard.general.string = l.today; copied = true }
                    }
                    if !l.saved.isEmpty { Button("Cofnij ostatnią", role: .destructive) { l.undo() } }
                }
                .onChange(of: l.saved.count) { copied = false }
                Section("Przypomnienia") {
                    if l.reminders.isEmpty { Text("Powiedz: przypomnij mi o 17 zadzwonić do mamy").foregroundStyle(.secondary) }
                    ForEach(l.reminders) { r in LabeledContent(r.text) { Text(r.date, format: .dateTime.day().month().hour().minute()) } }
                        .onDelete { $0.map { l.reminders[$0] }.forEach(l.remove) }
                }
                Section("Dziennik") {
                    ShareLink("Wyślij dziennik", item: l.logURL)
                    ShareLink("Wyślij serie", item: l.setsURL)
                    ForEach(Array(l.log.suffix(30).reversed().enumerated()), id: \.offset) { Text($0.element).font(.caption.monospaced()) }
                }
            }
            .navigationTitle("Pager")
        }
    }
}
