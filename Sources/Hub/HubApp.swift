import SwiftUI
import WebKit
import WidgetKit

@main
struct LamasHubApp: App {
    @StateObject var hub = HubState.shared
    @Environment(\.scenePhase) var phase
    @AppStorage("hub.theme", store: Shared.defaults) var theme = Theme.systeme.rawValue
    @AppStorage("hub.fond", store: Shared.defaults) var fond = "systeme"

    var body: some Scene {
        WindowGroup {
            Group {
                if hub.signedIn { HubHome() } else { HubLogin() }
            }
            .id(fond)
            .environmentObject(hub)
            .preferredColorScheme((Theme(rawValue: theme) ?? .systeme).scheme)
            .onOpenURL { hub.handle($0) }
            .onChange(of: phase) { _, p in if p == .active { hub.consumePending(); hub.refreshRemote(); Task { await LamasActivities.sync() } }
                if p == .background { BackgroundSync.schedule() } }
            .onReceive(NotificationCenter.default.publisher(for: Hub.openNotification)) { _ in hub.consumePending() }
        }
        // Rafraîchissement en arrière-plan (au bon vouloir d'iOS) : activités et widgets.
        .backgroundTask(.appRefresh(BackgroundSync.id)) {
            BackgroundSync.schedule()
            await LamasActivities.sync()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

/// Écran racine natif de chaque sous-appli.
extension SubApp {
    @MainActor @ViewBuilder var root: some View {
        switch id {
        case "clios": CliosModule().preferredColorScheme(.dark)
        case "palabre": PalabreModule().tint(Color(hex: tint2))
        case "logis": LogisModule().tint(Color(hex: tint2))
        default: RemoteModule(app: self)
        }
    }
}

@MainActor
final class HubState: ObservableObject {
    static let shared = HubState()
    @Published var signedIn = Hub.signedIn
    @Published var current: SubApp?

    func open(_ id: String?) {
        guard signedIn, let app = SubApp.find(id) else { return }
        current = app
    }
    func close() { current = nil }

    /// hub.json : applis distantes ajoutées ou modifiées sans nouvelle version.
    @Published var catalogVersion = 0
    func refreshRemote() {
        Task {
            if await Remote.refresh() {
                catalogVersion += 1
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    /// lamas://clios[/…] ; clios://… (ancienne appli) redirigé vers le module.
    func handle(_ url: URL) {
        Hub.pendingOpen = url.scheme == "lamas" ? url.host : url.scheme
        consumePending()
    }
    func consumePending() {
        guard let id = Hub.pendingOpen else { return }
        Hub.pendingOpen = nil
        open(id)
    }

    func didSignIn(app: SubApp, cookie: String) {
        Hub.setCookie(app.id, cookie)
        Hub.signedIn = true
        signedIn = true
        WidgetCenter.shared.reloadAllTimelines()
        consumePending()
    }

    /// Déconnexion globale : sessions des sous-applis + cookie du SSO.
    func signOut() {
        for a in SubApp.all { Hub.setCookie(a.id, nil) }
        Hub.signedIn = false
        current = nil
        signedIn = false
        let store = WKWebsiteDataStore.default()
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
        WidgetCenter.shared.reloadAllTimelines()
    }
}


func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    UIImpactFeedbackGenerator(style: style).impactOccurred()
}
