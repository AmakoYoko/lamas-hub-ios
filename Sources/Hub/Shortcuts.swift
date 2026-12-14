import AppIntents

/// Raccourcis proposés d'office à Siri / Spotlight / app Raccourcis.
struct HubShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenSubAppIntent(), phrases: [
            "Ouvrir \(\.$app) dans \(.applicationName)",
            "Ouvre \(\.$app) avec \(.applicationName)",
        ], shortTitle: "Ouvrir une appli", systemImageName: "square.grid.2x2")
        AppShortcut(intent: CarStatusIntent(), phrases: [
            "État de la Clio avec \(.applicationName)",
            "Où est la Clio avec \(.applicationName)",
        ], shortTitle: "État de la Clio", systemImageName: "car")
    }
}

/// CliOS : essence, batterie et stationnement, sans ouvrir l'appli.
struct CarStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "État de la Clio"
    static var description = IntentDescription("Essence, batterie et lieu de stationnement de la Clio Edison.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard Hub.cookie(SubApp.clios.id) != nil else { return .result(dialog: "Ouvre Lamas Hub pour te connecter.") }
        let lk = try await API.shared.get("/api/last-known")
        let fuel = Fmt.num(lk["fuel"].dbl), volt = Fmt.num(lk["env"]["voltage"].dbl, 1)
        let city = lk["parking"]["city"].str
        var msg = "Essence \(fuel) %, batterie \(volt) V."
        if let city { msg += " Garée à \(city)." }
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}
