import Foundation
import SwiftUI
import AppIntents
import ActivityKit

// LamasKit : ressources que le hub fournit aux sous-applis (natives ou distantes) pour les widgets
// et les Live Activities. Le contenu vient du serveur de chaque appli : on met à jour une appli
// côté serveur sans republier le hub. Seules les mises en page sont figées dans le hub.
//
// Widget       GET <serveur>/api/hub/widget?vue=<vue>&taille=<petit|moyen|grand|verrou>
//   { "titre", "sous_titre", "icone", "couleur", "lien",          // lien : URL (lamas://…), sinon l'appli
//     "valeurs": [{ "libelle", "valeur", "unite", "icone", "ton" }],
//     "jauge":   { "libelle", "valeur", "max", "unite", "ton" },
//     "lignes":  [{ "texte", "detail", "icone", "ton" }],
//     "rafraichir": 900 }                                          // secondes (5 min mini)
// Activités    GET <serveur>/api/hub/activites
//   { "activites": [{ "id", "titre", "etat", "detail", "icone", "couleur", "ton",
//                     "progression": 0…1, "debut": epoch, "fin": epoch }] }
//   Une activité absente de la liste est terminée. Une réponse d'action (écran distant) peut aussi
//   porter « activite » (un objet, avec "terminer": true pour l'arrêter).
// Tons : ok, warn, err, info (sinon couleur de l'appli).

// MARK: - Choix d'une appli (catalogue complet, applis distantes comprises)

struct LamasAppEntity: AppEntity {
    let id: String
    let name: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Appli Lamas"
    static var defaultQuery = LamasAppQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    init(_ a: SubApp) { id = a.id; name = a.name }
    var app: SubApp? { SubApp.find(id) }
}

struct LamasAppQuery: EntityQuery {
    func entities(for ids: [String]) async throws -> [LamasAppEntity] { ids.compactMap { SubApp.find($0).map(LamasAppEntity.init) } }
    func suggestedEntities() async throws -> [LamasAppEntity] { SubApp.all.map(LamasAppEntity.init) }
    func defaultResult() async -> LamasAppEntity? { SubApp.visible.first.map(LamasAppEntity.init) }
}

// MARK: - Tons et couleurs

enum Ton {
    static func color(_ s: String?, _ app: SubApp?) -> Color {
        switch s {
        case "ok": return Color(hex: 0x32d74b)
        case "warn": return Color(hex: 0xffcc00)
        case "err": return Color(hex: 0xff453a)
        case "info": return Color(hex: 0x0a84ff)
        default:
            if let s, let v = UInt32(s.replacingOccurrences(of: "#", with: ""), radix: 16) { return Color(hex: v) }
            return Color(hex: app?.tint ?? 0xffb84d)
        }
    }
}

// MARK: - Live Activity générique

struct LamasActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var titre: String
        var etat: String
        var detail: String?
        var icone: String?
        var ton: String?
        var progression: Double?
        var debut: Date?
        var fin: Date?
    }
    var app: String
    var key: String
    var couleur: String?
}

extension LamasActivityAttributes.ContentState {
    init(_ j: J, app: SubApp?) {
        titre = j["titre"].str ?? app?.name ?? "Lamas"
        etat = j["etat"].str ?? ""
        detail = j["detail"].str
        icone = j["icone"].str ?? app?.icon
        ton = j["ton"].str
        progression = j["progression"].dbl.map { min(max($0, 0), 1) }
        debut = Fmt.epoch(j["debut"].dbl)
        fin = Fmt.epoch(j["fin"].dbl)
    }
}

#if !WIDGET
/// Démarre, met à jour et arrête les Live Activities des sous-applis (compte gratuit : pas de push,
/// mises à jour quand le hub tourne ; les comptes à rebours `fin` avancent seuls).
enum LamasActivities {
    static var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    static func current(_ app: String, _ key: String) -> Activity<LamasActivityAttributes>? {
        Activity<LamasActivityAttributes>.activities.first { $0.attributes.app == app && $0.attributes.key == key }
    }

    /// Applique une activité décrite en JSON (création, mise à jour ou fin).
    static func apply(_ j: J, app: SubApp) async {
        guard enabled, let key = j["id"].str else { return }
        let state = LamasActivityAttributes.ContentState(j, app: app)
        let stale = state.fin.map { $0.addingTimeInterval(15 * 60) }
        if let a = current(app.id, key) {
            if j["terminer"].bool == true { await a.end(.init(state: state, staleDate: nil), dismissalPolicy: .default); return }
            await a.update(.init(state: state, staleDate: stale))
        } else if j["terminer"].bool != true {
            let attrs = LamasActivityAttributes(app: app.id, key: key, couleur: j["couleur"].str)
            _ = try? Activity.request(attributes: attrs, content: .init(state: state, staleDate: stale), pushType: nil)
        }
    }

    /// Synchronise avec /api/hub/activites de chaque appli connectée.
    static func sync() async {
        guard enabled else { return }
        for app in SubApp.catalog where Hub.cookie(app.id) != nil {
            guard let r = try? await API(app: app).get("/api/hub/activites"), r["activites"].exists else { continue }
            let list = r["activites"].arr
            for j in list { await apply(j, app: app) }
            let keys = Set(list.compactMap { $0["id"].str })
            for a in Activity<LamasActivityAttributes>.activities where a.attributes.app == app.id && !keys.contains(a.attributes.key) {
                await a.end(nil, dismissalPolicy: .default)
            }
        }
    }
}

import BackgroundTasks

enum BackgroundSync {
    static let id = "one.lamas.hub.refresh"
    static func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: id)
        r.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
}
#endif
