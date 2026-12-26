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
    let tint2: UInt32
    let defaultServer: String
    var cookieName = "session"
    var loginPath = "/auth/login"
    /// Appli distante : chemin de son écran d'accueil JSON (écrans pilotés par le serveur, Modules/Remote).
    var screen: String? = nil
    /// Onglets d'une appli distante (hub.json « onglets ») : chacun ouvre son écran racine.
    var tabs: [RemoteTab] = []

    static let clios = SubApp(id: "clios", name: "CliOS", subtitle: "Clio Edison", icon: "car",
                              tint: 0xffb84d, tint2: 0xff8a5c, defaultServer: "https://clios.myplix.eu", loginPath: "/auth/sso/login")
    static let palabre = SubApp(id: "palabre", name: "Palabre", subtitle: "Claude", icon: "message-circle",
                                tint: 0xe8906f, tint2: 0xc8623f, defaultServer: "https://palabre.lamas.one", cookieName: "palabre_sess")
    static let logis = SubApp(id: "logis", name: "Logis", subtitle: "Maison", icon: "house",
                              tint: 0xf2a65a, tint2: 0xe8833a, defaultServer: "https://logis.lamas.one", cookieName: "logis_sess")
    static let native: [SubApp] = [palabre, logis, clios]
    static var catalog: [SubApp] { native + Remote.apps.filter { r in !native.contains { $0.id == r.id } } }
    /// Ordre et visibilité choisis dans les réglages du hub.
    static var all: [SubApp] {
        let order = Shared.defaults.stringArray(forKey: "hub.order") ?? []
        return catalog.sorted { (order.firstIndex(of: $0.id) ?? 99, $0.id) < (order.firstIndex(of: $1.id) ?? 99, $1.id) }
    }
    static var visible: [SubApp] {
        let hidden = Set(Shared.defaults.stringArray(forKey: "hub.hidden") ?? [])
        return all.filter { !hidden.contains($0.id) }
    }
    static func find(_ id: String?) -> SubApp? { catalog.first { $0.id == id } }

    var server: String {
        get { Shared.defaults.string(forKey: "\(id).server") ?? defaultServer }
        nonmutating set { Shared.defaults.set(newValue.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")), forKey: "\(id).server") }
    }
    var host: String { URL(string: server)?.host ?? "" }
    var url: URL { URL(string: "lamas://\(id)")! }
}

struct RemoteTab: Hashable { let titre: String; let icone: String; let ecran: String }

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
    case palabre, logis, clios
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Appli Lamas"
    static var caseDisplayRepresentations: [SubAppEnum: DisplayRepresentation] = [
        .palabre: DisplayRepresentation(title: "Palabre", subtitle: "Claude"),
        .logis: DisplayRepresentation(title: "Logis", subtitle: "Maison"),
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
