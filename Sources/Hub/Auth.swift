import SwiftUI
import WebKit

// Authentification globale : une seule connexion au SSO Lamas (sso.lamas.one), dont le cookie
// reste dans le magasin web par défaut de l'appli. Chaque sous-appli obtient ensuite sa propre
// session en rejouant son /auth/sso/login dans une vue web invisible : le SSO, déjà ouvert,
// redirige aussitôt et on récupère le cookie de la sous-appli. Si le SSO demande quelque chose,
// la vue web s'affiche.

struct HubLogin: View {
    @EnvironmentObject var hub: HubState
    @State private var showWeb = false
    private let anchor = SubApp.all[0]

    var body: some View {
        ZStack {
            T.bg.ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 26).fill(T.surface).frame(width: 96, height: 96)
                    Lc("layout-grid", size: 46).foregroundStyle(T.accent)
                }
                Text("Lamas Hub").font(.system(size: 34, weight: .bold)).foregroundStyle(T.text)
                Text("Toutes tes applis Lamas").foregroundStyle(T.text2)
                Spacer()
                Button { haptic(); showWeb = true } label: {
                    Label { Text("Se connecter avec Lamas") } icon: { Lc("log-in", size: 18) }
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(T.accent, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(Color(hex: 0x1c1300))
                }
            }
            .padding(28)
        }
        .sheet(isPresented: $showWeb) {
            NavigationStack {
                SSOWeb(app: anchor) { cookie in showWeb = false; hub.didSignIn(app: anchor, cookie: cookie) }
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("Connexion").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { showWeb = false } } }
            }
        }
    }
}

/// Affiche `content` dès que la sous-appli a sa session ; sinon l'obtient en silence.
struct SessionGate<C: View>: View {
    let app: SubApp
    let ready: Bool
    let onCookie: (String) -> Void
    @ViewBuilder let content: () -> C
    @State private var needsUser = false
    @State private var attempt = 0

    var body: some View {
        if ready {
            content()
        } else {
            ZStack {
                T.bg.ignoresSafeArea()
                SSOWeb(app: app, done: onCookie, needsUser: { needsUser = true })
                    .id(attempt)
                    .opacity(needsUser ? 1 : 0)
                if !needsUser {
                    VStack(spacing: 14) {
                        Lc(app.icon, size: 40).foregroundStyle(Color(hex: app.tint))
                        ProgressView().tint(T.text2)
                        Text("Connexion à \(app.name)…").font(.footnote).foregroundStyle(T.text2)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                Button { HubState.shared.close() } label: { Lc("x", size: 18).padding(12).background(.ultraThinMaterial, in: Circle()) }
                    .padding(.leading, 14).foregroundStyle(T.text)
            }
            .onAppear { needsUser = false; attempt += 1 }
        }
    }
}

/// Parcours SSO d'une sous-appli dans une vue web (magasin de cookies persistant, partagé).
struct SSOWeb: UIViewRepresentable {
    let app: SubApp
    let done: (String) -> Void
    var needsUser: () -> Void = {}

    func makeCoordinator() -> Coord { Coord(app: app, done: done, needsUser: needsUser) }
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.navigationDelegate = context.coordinator
        w.load(URLRequest(url: URL(string: app.server + "/auth/sso/login")!))
        return w
    }
    func updateUIView(_ v: WKWebView, context: Context) {}

    final class Coord: NSObject, WKNavigationDelegate {
        let app: SubApp
        let done: (String) -> Void
        let needsUser: () -> Void
        var finished = false
        weak var web: WKWebView?
        var timer: Timer?
        init(app: SubApp, done: @escaping (String) -> Void, needsUser: @escaping () -> Void) {
            self.app = app; self.done = done; self.needsUser = needsUser
        }
        deinit { timer?.invalidate() }

        /// Certains retours SSO pointent vers http:// (bloqué par ATS) : réécrits en https.
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            web = w; startPolling()
            if let u = a.request.url, u.scheme == "http", u.host == app.host,
               var c = URLComponents(url: u, resolvingAgainstBaseURL: false) {
                c.scheme = "https"
                if let fixed = c.url { decisionHandler(.cancel); w.load(URLRequest(url: fixed)); return }
            }
            decisionHandler(.allow)
        }
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
            // Page du SSO affichée et chargée : il attend une saisie.
            if w.url?.host == Hub.ssoHost {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, weak w] in
                    guard let self, let w, !self.finished, w.url?.host == Hub.ssoHost else { return }
                    self.needsUser()
                }
            }
            check(w)
        }
        func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { check(w) }
        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { check(w); needsUser() }

        func startPolling() {
            guard timer == nil else { return }
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                if let self, let w = self.web { self.check(w) }
            }
        }

        func check(_ w: WKWebView) {
            guard !finished else { return }
            // Revenu sur la sous-appli hors des pages de connexion (sinon cookie encore anonyme).
            guard let url = w.url, url.host == app.host,
                  !url.path.hasPrefix("/login"), !url.path.hasPrefix("/auth") else { return }
            let host = app.host, name = app.cookieName
            w.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                guard let c = cookies.first(where: { $0.name == name && host.hasSuffix($0.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))) }) else { return }
                DispatchQueue.main.async {
                    guard !self.finished else { return }
                    self.finished = true
                    self.timer?.invalidate()
                    self.done(c.value)
                }
            }
        }
    }
}
