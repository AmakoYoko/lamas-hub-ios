import SwiftUI
import UniformTypeIdentifiers

// Accueil du hub (socle v2) : salutation, grille des applis, réglages.

struct HubHome: View {
    @EnvironmentObject var hub: HubState
    @State private var showSettings = false
    @State private var iconFor: SubApp?
    @State private var refresh = 0
    private let cols = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        return h < 5 ? "Bonne nuit" : h < 12 ? "Bonjour" : h < 18 ? "Bon après-midi" : "Bonsoir"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                            .font(.subheadline.weight(.medium)).foregroundStyle(S.text2)
                        Text(greeting).font(.system(size: 34, weight: .bold)).foregroundStyle(S.text)
                    }
                    .padding(.horizontal, 4)

                    LazyVGrid(columns: cols, spacing: 14) {
                        ForEach(SubApp.visible) { app in
                            Button { haptic(); hub.open(app.id) } label: { AppTile(app: app) }
                                .buttonStyle(PressStyle())
                                .contextMenu {
                                    Button { hub.open(app.id) } label: { Label { Text("Ouvrir") } icon: { Lc("arrow-up-right") } }
                                    Button { iconFor = app } label: { Label { Text("Icône pour Raccourcis") } icon: { Lc("image-down") } }
                                }
                        }
                    }
                }
                .padding(16)
                .id("\(refresh)-\(hub.catalogVersion)")
            }
            .socleBackground()
            .refreshable { hub.refreshRemote() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { haptic(); showSettings = true } label: { Lc("settings", size: 20) }.tint(S.text)
                }
            }
        }
        .sheet(isPresented: $showSettings, onDismiss: { refresh += 1 }) { HubSettings() }
        .sheet(item: $iconFor) { IconExport(app: $0).presentationDetents([.large]) }
        .fullScreenCover(item: $hub.current) { app in app.root }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

struct AppTile: View {
    let app: SubApp
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AppGlyph(app: app, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.headline).foregroundStyle(S.text)
                Text(app.subtitle).font(.footnote).foregroundStyle(S.text2)
            }
        }
        .socleCard()
    }
}

// MARK: - Réglages

struct HubSettings: View {
    @EnvironmentObject var hub: HubState
    @Environment(\.dismiss) var dismiss
    @AppStorage("hub.theme", store: Shared.defaults) var theme = Theme.systeme.rawValue
    @AppStorage("hub.fond", store: Shared.defaults) var fond = "systeme"
    @State private var apps = SubApp.all
    @State private var hidden = Set(Shared.defaults.stringArray(forKey: "hub.hidden") ?? [])
    @State private var confirmOut = false

    var body: some View {
        NavigationStack {
            List {
                Section("Apparence") {
                    Picker(selection: $theme) {
                        ForEach(Theme.allCases) { Text($0.label).tag($0.rawValue) }
                    } label: { Label { Text("Thème") } icon: { Lc("sun-moon") } }
                    Picker(selection: $fond) {
                        Text("Gris iOS").tag("systeme")
                        Text("Crème").tag("creme")
                    } label: { Label { Text("Fond") } icon: { Lc("palette") } }
                }
                Section {
                    ForEach(apps) { app in
                        HStack(spacing: 12) {
                            AppGlyph(app: app, size: 32)
                            Text(app.name)
                            Spacer()
                            Toggle("", isOn: Binding(get: { !hidden.contains(app.id) }, set: { on in
                                if on { hidden.remove(app.id) } else { hidden.insert(app.id) }
                                Shared.defaults.set(Array(hidden), forKey: "hub.hidden")
                            })).labelsHidden()
                        }
                    }
                    .onMove { from, to in
                        apps.move(fromOffsets: from, toOffset: to)
                        Shared.defaults.set(apps.map(\.id), forKey: "hub.order")
                    }
                } header: { Text("Applis") } footer: { Text("Glisse pour réordonner, l'interrupteur affiche ou masque l'appli sur l'accueil.") }
                Section {
                    ForEach(SubApp.catalog) { app in
                        NavigationLink { IconExport(app: app) } label: {
                            HStack(spacing: 12) { AppGlyph(app: app, size: 32); Text("Icône \(app.name)") }
                        }
                    }
                } header: { Text("Icônes et raccourcis") } footer: { Text("Pour poser une appli directement sur l'écran d'accueil via l'app Raccourcis.") }
                Section("Serveurs") {
                    ForEach(SubApp.catalog) { app in ServerField(app: app) }
                }
                Section {
                    Button(role: .destructive) { confirmOut = true } label: { Label { Text("Se déconnecter de Lamas") } icon: { Lc("log-out") } }
                }
                Section {
                    Text("Lamas Hub \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                        .font(.footnote).foregroundStyle(S.text3).frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)
            }
            .navigationTitle("Réglages").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
            .confirmationDialog("Se déconnecter de toutes les applis ?", isPresented: $confirmOut, titleVisibility: .visible) {
                Button("Se déconnecter", role: .destructive) { dismiss(); hub.signOut() }
            }
        }
        .preferredColorScheme((Theme(rawValue: theme) ?? .systeme).scheme)
    }
}

struct ServerField: View {
    let app: SubApp
    @State private var value: String
    init(app: SubApp) { self.app = app; _value = State(initialValue: app.server) }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(app.name).font(.caption).foregroundStyle(S.text2)
            TextField(app.defaultServer, text: $value)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                .onSubmit {
                    app.server = value.isEmpty ? app.defaultServer : value
                    Hub.setCookie(app.id, nil)
                }
        }
    }
}

// MARK: - Icône à télécharger (raccourci d'écran d'accueil)

struct IconFile: Transferable {
    let app: SubApp
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { f in await f.png() }
            .suggestedFileName { "\($0.app.name).png" }
    }
    @MainActor func png() -> Data { IconFile.render(app).pngData() ?? Data() }

    /// Icône plein cadre 1024 px (iOS arrondit lui-même les coins sur l'écran d'accueil).
    @MainActor static func render(_ app: SubApp) -> UIImage {
        let v = ZStack {
            S.grad(app)
            Lc(app.icon, size: 520).foregroundStyle(.white)
        }.frame(width: 1024, height: 1024)
        let r = ImageRenderer(content: v)
        r.scale = 1
        return r.uiImage ?? UIImage()
    }
}

struct IconExport: View {
    let app: SubApp
    @State private var saved = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                AppGlyph(app: app, size: 120).shadow(color: Color(hex: app.tint2).opacity(0.35), radius: 18, y: 8)
                    .padding(.top, 20)
                Text(app.name).font(.title2.bold())
                HStack(spacing: 12) {
                    ShareLink(item: IconFile(app: app), preview: SharePreview(app.name, image: Image(uiImage: IconFile.render(app)))) {
                        Label { Text("Partager") } icon: { Lc("share") }.frame(maxWidth: .infinity).padding(.vertical, 13)
                    }
                    .buttonStyle(.bordered)
                    Button {
                        UIImageWriteToSavedPhotosAlbum(IconFile.render(app), nil, nil, nil)
                        haptic(.medium); saved = true
                    } label: {
                        Label { Text(saved ? "Enregistrée" : "Dans Photos") } icon: { Lc(saved ? "check" : "image-down") }
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .tint(Color(hex: app.tint2))

                VStack(alignment: .leading, spacing: 12) {
                    Text("Créer le raccourci").font(.headline)
                    step(1, "Enregistre l'icône dans Photos.")
                    step(2, "Dans l'app Raccourcis, crée un raccourci avec l'action « Ouvrir une appli Lamas » et choisis \(app.name).")
                    step(3, "Partager › Sur l'écran d'accueil, touche l'icône et choisis la photo enregistrée.")
                    Text("Lien direct, utilisable aussi dans « Ouvrir l'URL » : lamas://\(app.id)")
                        .font(.footnote).foregroundStyle(S.text2).textSelection(.enabled)
                }
                .socleCard()
            }
            .padding(16)
        }
        .socleBackground()
        .navigationTitle("Icône").navigationBarTitleDisplayMode(.inline)
    }

    func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.footnote.bold()).foregroundStyle(.white).frame(width: 22, height: 22)
                .background(Color(hex: app.tint2), in: Circle())
            Text(t).font(.subheadline).foregroundStyle(S.text)
        }
    }
}

/// Bouton de retour au hub, commun aux modules au design socle.
struct HubBackButton: View {
    var body: some View {
        Button { haptic(); HubState.shared.close() } label: { Lc("layout-grid", size: 19) }
            .tint(S.text)
            .accessibilityLabel("Lamas Hub")
    }
}
