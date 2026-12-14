import Foundation
import AppIntents

// Partagé entre Lamas Hub et ses widgets : catalogue des sous-applis, sessions, intents d'ouverture.

/// Une sous-appli du hub. Pour en ajouter une : une entrée ici, un cas dans `SubAppEnum`,
/// et son écran racine dans `SubApp.root` (Sources/Hub/HubApp.swift).
struct SubApp: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let icon: String          // icône Lucide (catalogue Icons)
    let tint: UInt32
    let defaultServer: String
    var cookieName = "session"

    static let clios = SubApp(id: "clios", name: "CliOS", subtitle: "Clio Edison", icon: "car",
                              tint: 0xffb84d, defaultServer: "https://clios.myplix.eu")
    static let all: [SubApp] = [clios]
    static func find(_ id: String?) -> SubApp? { all.first { $0.id == id } }

    var server: String {
        get { Shared.defaults.string(forKey: "\(id).server") ?? defaultServer }
        nonmutating set { Shared.defaults.set(newValue.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")), forKey: "\(id).server") }
    }
    var host: String { URL(string: server)?.host ?? "" }
    var url: URL { URL(string: "lamas://\(id)")! }
}

enum Hub {
    static let ssoHost = "sso.lamas.one"
    static func cookie(_ id: String) -> String? { Shared.defaults.string(forKey: "cookie.\(id)") }
    static func setCookie(_ id: String, _ v: String?) { Shared.defaults.set(v, forKey: "cookie.\(id)") }
    /// Connexion SSO globale faite (le cookie du SSO vit dans le magasin web de l'appli).
    static var signedIn: Bool {
        get { Shared.defaults.bool(forKey: "hub.signedIn") }
        set { Shared.defaults.set(newValue, forKey: "hub.signedIn") }
    }
    /// Sous-appli à ouvrir au prochain passage au premier plan (intents, contrôles).
    static var pendingOpen: String? {
        get { Shared.defaults.string(forKey: "hub.pending") }
        set { Shared.defaults.set(newValue, forKey: "hub.pending") }
    }
    static let openNotification = Notification.Name("one.lamas.hub.open")
}

enum SubAppEnum: String, AppEnum {
    case clios
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Appli Lamas"
    static var caseDisplayRepresentations: [SubAppEnum: DisplayRepresentation] = [
        .clios: DisplayRepresentation(title: "CliOS", subtitle: "Clio Edison"),
    ]
    var app: SubApp { SubApp.find(rawValue)! }
}

/// Ouvre une sous-appli (Siri, Raccourcis, bouton Action, Centre de contrôle).
struct OpenSubAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Ouvrir une appli Lamas"
    static var description = IntentDescription("Ouvre directement une sous-appli de Lamas Hub.")
    static var openAppWhenRun = true

    @Parameter(title: "Appli") var app: SubAppEnum

    init() {}
    init(app: SubAppEnum) { self.app = app }

    @MainActor
    func perform() async throws -> some IntentResult {
        Hub.pendingOpen = app.rawValue
        NotificationCenter.default.post(name: Hub.openNotification, object: app.rawValue)
        return .result()
    }
}
