import AppIntents

/// Przycisk czynności: włącza słuchanie, a gdy Pager już słucha, od razu czeka na pytanie.
struct PressIntent: AppIntent {
    static var title: LocalizedStringResource = "Mów do Pagera"
    static var description = IntentDescription("Włącza słuchanie. Gdy Pager już słucha, następne zdanie jest pytaniem.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if let l = Listener.current { l.press() } else { Listener.pressed = true }
        return .result()
    }
}

struct PagerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PressIntent(), phrases: ["Mów do \(.applicationName)"], shortTitle: "Mów do Pagera", systemImageName: "mic.fill")
    }
}
