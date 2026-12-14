import SwiftUI
import WebKit
import WidgetKit

@main
struct LamasHubApp: App {
    @StateObject var hub = HubState.shared
    @Environment(\.scenePhase) var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if hub.signedIn { HubHome() } else { HubLogin() }
            }
            .environmentObject(hub)
            .tint(T.accent)
            .preferredColorScheme(.dark)
            .onOpenURL { hub.handle($0) }
            .onChange(of: phase) { _, p in if p == .active { hub.consumePending() } }
            .onReceive(NotificationCenter.default.publisher(for: Hub.openNotification)) { _ in hub.consumePending() }
        }
    }
}

/// Écran racine natif de chaque sous-appli.
extension SubApp {
    @MainActor @ViewBuilder var root: some View {
        switch id {
        case "clios": CliosModule()
        default: Text(name)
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

struct HubHome: View {
    @EnvironmentObject var hub: HubState
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: cols, spacing: 14) {
                    ForEach(SubApp.all) { app in
                        Button { haptic(); hub.open(app.id) } label: { AppTile(app: app) }.buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationTitle("Lamas")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) { hub.signOut() } label: { Label("Se déconnecter", image: "log-out") }
                    } label: { Lc("user", size: 20) }
                }
            }
        }
        .fullScreenCover(item: $hub.current) { app in app.root }
    }
}

struct AppTile: View {
    let app: SubApp
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: app.tint).opacity(0.16)).frame(width: 52, height: 52)
                Lc(app.icon, size: 26).foregroundStyle(Color(hex: app.tint))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.headline).foregroundStyle(T.text)
                Text(app.subtitle).font(.footnote).foregroundStyle(T.text2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(T.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(T.line, lineWidth: 1))
    }
}

func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    UIImpactFeedbackGenerator(style: style).impactOccurred()
}
