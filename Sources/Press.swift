import AppIntents

/// Przycisk czynności: pierwsze naciśnięcie włącza słuchanie, drugie wyłącza. Bez drugiego Pager słucha cały czas.
struct PressIntent: AppIntent {
    static var title: LocalizedStringResource = "Pager: słuchaj / nie słuchaj"
    static var description = IntentDescription("Włącza słuchanie, a gdy Pager już słucha, wyłącza je.")

    // Wyłączenie działa w tle, także na zablokowanym telefonie. Mikrofon system pozwala włączyć tylko otwartej aplikacji.
    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }
    #else
    static var openAppWhenRun = true
    #endif

    @MainActor
    func perform() async throws -> some IntentResult {
        if let l = Listener.current, l.running {
            l.press()
            for _ in 0..<50 where l.running { try? await Task.sleep(nanoseconds: 100_000_000) }
            return .result()
        }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), systemContext.currentMode.canContinueInForeground {
            try await continueInForeground(alwaysConfirm: false)
        }
        #endif
        if let l = Listener.current { l.press() } else { Listener.pressed = true }
        return .result()
    }
}

struct PagerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PressIntent(), phrases: ["Przełącz \(.applicationName)"], shortTitle: "Słuchaj / nie słuchaj", systemImageName: "mic.fill")
    }
}
