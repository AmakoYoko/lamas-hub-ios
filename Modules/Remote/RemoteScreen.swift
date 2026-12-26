import SwiftUI

// Écrans pilotés par le serveur. Une appli distante (hub.json) sert des écrans JSON :
// { "titre", "rafraichir": s, "cartes": [carte Palabre…] }. Briques des cartes + `nav`.
// Actions : { "label", "ouvre": "/chemin" } (écran suivant) ou
// { "label", "appel": { "methode", "chemin", "corps" }, "confirmer": "texte" } (API puis rechargement).

struct RemoteModule: View {
    let app: SubApp
    @State private var ready: Bool
    @State private var toast: String?

    init(app: SubApp) { self.app = app; _ready = State(initialValue: Hub.cookie(app.id) != nil) }

    var body: some View {
        SessionGate(app: app, ready: ready) { Hub.setCookie(app.id, $0); ready = true } content: {
            if app.tabs.isEmpty {
                RemoteStack(app: app, start: app.screen ?? "/api/hub/ecran", flash: flash, expired: expired)
            } else {
                TabView {
                    ForEach(app.tabs, id: \.ecran) { t in
                        RemoteStack(app: app, start: t.ecran, flash: flash, expired: expired)
                            .tabItem { Label { Text(t.titre) } icon: { Image(t.icone).renderingMode(.template) } }
                    }
                }
            }
        }
        .overlay(alignment: .bottom) { ToastView(text: toast) }
    }

    func flash(_ m: String) {
        toast = m
        Task { try? await Task.sleep(nanoseconds: 2_600_000_000); if toast == m { toast = nil } }
    }
    func expired() { Hub.setCookie(app.id, nil); ready = false }
}

/// Pile de navigation d'un onglet (ou de l'appli sans onglets).
struct RemoteStack: View {
    let app: SubApp
    let start: String
    let flash: (String) -> Void
    let expired: () -> Void
    @State private var path: [String] = []
    var body: some View {
        NavigationStack(path: $path) {
            RemoteScreen(app: app, path: start, root: true, push: { path.append($0) }, flash: flash, expired: expired)
                .navigationDestination(for: String.self) { p in
                    RemoteScreen(app: app, path: p, root: false, push: { path.append($0) }, flash: flash, expired: expired)
                }
        }
    }
}

struct RemoteScreen: View {
    let app: SubApp
    let path: String
    let root: Bool
    let push: (String) -> Void
    let flash: (String) -> Void
    let expired: () -> Void

    @State private var screen = J(nil)
    @State private var error: String?
    @State private var pending: J?

    var api: API { API(app: app) }

    var body: some View {
        if screen["fil"].exists {
            ChatScreen(app: app, path: path, push: push, flash: flash, expired: expired, initial: screen)
        } else { cards }
    }

    var cards: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let s = screen["sous_titre"].str { Text(s).font(.subheadline).foregroundStyle(S.text2).padding(.horizontal, 4) }
                ForEach(screen["cartes"].arr.indices, id: \.self) { i in
                    let c = screen["cartes"][i]
                    if NativeBrick.types.contains(c["type"].str ?? "") { NativeBrickView(app: app, b: c, act: act) }
                    else { CarteView(c: c, send: { _ in }, act: act) }
                }
                if let error {
                    VStack(spacing: 10) {
                        Lc("wifi-off", size: 28).foregroundStyle(S.text3)
                        Text(error).font(.subheadline).foregroundStyle(S.text2).multilineTextAlignment(.center)
                        Button("Réessayer") { Task { await load() } }.buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity).padding(40)
                } else if !screen.exists {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(screen["marges"].dbl.map { CGFloat($0) } ?? 16)
        }
        .refreshable { await load() }
        .socleBackground()
        .navigationTitle(screen["titre"].str ?? (root ? app.name : ""))
        .navigationBarTitleDisplayMode(screen["grand_titre"].bool == false ? .inline : .automatic)
        .toolbar { if root { ToolbarItem(placement: .topBarLeading) { HubBackButton() } } }
        .task(id: path) {
            await load()
            while let s = screen["rafraichir"].dbl, s >= 5, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
                await load()
            }
        }
        .confirmationDialog(pending?["confirmer"].str ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            Button(pending?["label"].str ?? "Confirmer", role: pending?["ton"].str == "err" ? .destructive : nil) {
                if let p = pending { call(p) }
                pending = nil
            }
        }
    }

    func load() async {
        do { screen = try await api.get(path); error = nil }
        catch APIError.unauthorized { expired() }
        catch { if !screen.exists || (error as? URLError)?.code != .cancelled { self.error = error.localizedDescription } }
    }

    func act(_ it: J) {
        if let p = it["ouvre"].str { push(p); return }
        if it["appel"].exists {
            if it["confirmer"].exists { pending = it } else { call(it) }
        }
    }

    func call(_ it: J) {
        let a = it["appel"]
        Task {
            do {
                let r = try await api.call(a["chemin"].str ?? path, method: a["methode"].str ?? "POST",
                                           body: a["corps"].v ?? [String: Any]())
                haptic(.medium)
                if r["activite"].exists { await LamasActivities.apply(r["activite"], app: app) }
                flash(r["message"].str ?? it["ok"].str ?? "Fait")
                if let p = r["ouvre"].str { push(p) } else { await load() }
            } catch APIError.unauthorized { expired() }
            catch { flash(error.localizedDescription) }
        }
    }
}
