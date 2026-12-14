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
        AppShortcut(intent: LogisSceneIntent(), phrases: [
            "Lance \(\.$scene) avec \(.applicationName)",
            "Scène \(\.$scene) dans \(.applicationName)",
        ], shortTitle: "Scène Logis", systemImageName: "house")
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

// MARK: - Logis : scènes pour Siri et Raccourcis

struct LogisScene: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Scène Logis"
    static var defaultQuery = LogisSceneQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct LogisSceneQuery: EntityQuery {
    func all() async throws -> [LogisScene] {
        try await API(app: .logis).get("/api/scenes").arr.compactMap { s in
            s["id"].str.map { LogisScene(id: $0, name: s["name"].str ?? $0) }
        }
    }
    func entities(for ids: [String]) async throws -> [LogisScene] { try await all().filter { ids.contains($0.id) } }
    func suggestedEntities() async throws -> [LogisScene] { try await all() }
}

struct LogisSceneIntent: AppIntent {
    static var title: LocalizedStringResource = "Lancer une scène Logis"
    static var description = IntentDescription("Active une scène de la maison.")
    @Parameter(title: "Scène") var scene: LogisScene

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard Hub.cookie(SubApp.logis.id) != nil else { return .result(dialog: "Ouvre Logis dans Lamas Hub pour te connecter.") }
        try await API(app: .logis).post("/api/scenes/\(scene.id)/activate")
        return .result(dialog: IntentDialog(stringLiteral: "\(scene.name) activée."))
    }
}
