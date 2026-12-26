import Foundation

/// Applis distantes déclarées dans hub.json (dépôt lamas-ios) : ajoutées au hub sans nouvelle version.
/// Le fichier est mis en cache dans le groupe d'applis (le widget lanceur le lit aussi).
enum Remote {
    static let url = URL(string: "https://raw.githubusercontent.com/AmakoYoko/lamas-ios/main/hub.json")!

    static var apps: [SubApp] {
        guard let d = Shared.defaults.data(forKey: "hub.remote") else { return [] }
        return J.parse(d)["apps"].arr.compactMap(app)
    }

    static func app(_ a: J) -> SubApp? {
        guard let id = a["id"].str, let name = a["nom"].str, let server = a["serveur"].str else { return nil }
        func hex(_ s: String?, _ d: UInt32) -> UInt32 { s.flatMap { UInt32($0.replacingOccurrences(of: "#", with: ""), radix: 16) } ?? d }
        var app = SubApp(id: id, name: name, subtitle: a["sous_titre"].str ?? "", icon: a["icone"].str ?? "app-window",
                      tint: hex(a["couleur"].str, 0x8e8e93), tint2: hex(a["couleur2"].str ?? a["couleur"].str, 0x636366),
                      defaultServer: server, cookieName: a["cookie"].str ?? "session", loginPath: a["connexion"].str ?? "/auth/login",
                      screen: a["ecran"].str ?? "/api/hub/ecran")
        app.tabs = a["onglets"].arr.compactMap { t in
            t["ecran"].str.map { RemoteTab(titre: t["titre"].str ?? "", icone: t["icone"].str ?? "circle", ecran: $0) }
        }
        return app
    }

    /// Recharge hub.json ; vrai si le contenu a changé.
    @discardableResult
    static func refresh() async -> Bool {
        var r = URLRequest(url: url)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (d, resp) = try? await URLSession.shared.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200, J.parse(d)["apps"].exists else { return false }
        if d == Shared.defaults.data(forKey: "hub.remote") { return false }
        Shared.defaults.set(d, forKey: "hub.remote")
        return true
    }
}
