import SwiftUI
import PhotosUI

// Briques natives des écrans distants : une appli décrite dans hub.json obtient une interface iOS
// fluide sans nouvelle version du hub. Dans « cartes », un élément dont le `type` est l'un de ceux-ci
// est rendu en natif (pleine largeur), les autres restent des cartes Palabre.
//
//   { "type": "grille", "colonnes": 3, "items": [{ "image", "titre", "detail", "point": true, "ouvre" }] }
//   { "type": "conversations", "items": [{ "image", "titre", "apercu", "heure", "non_lus", "ouvre" }] }
//   { "type": "galerie", "images": ["url"] }                      // photos en pleine largeur, glisser, zoom
//   { "type": "entete", "titre", "sous_titre", "texte" }          // grand titre de profil
//   { "type": "pilules", "items": [{ "texte", "ouvre" }] }
//   { "type": "infos", "items": [["Libellé", "valeur"]] }         // liste groupée iOS
//
// Écran « fil » (discussion) : au lieu de « cartes », l'écran porte
//   "fil": { "messages": [{ "id", "moi": bool, "texte", "image", "heure", "jour" }],
//            "envoi": { "chemin", "corps": {…}, "champ": "text",     // POST, le texte est ajouté sous `champ`
//                       "image": { "chemin", "galerie", "nom_galerie" } }, // facultatif : POST corps + data (JPEG base64) ou media_id ;
//                                                                         //   galerie GET → { "images": [{ "id", "url" }] }
//            "live": "/chemin",                                       // empreinte texte, sondée toutes les 3 s
//            "avatar": "url", "ouvre": "/écran du profil" }
// Les images relatives (/media/…) passent par le cookie de l'appli.

// MARK: - Images (cookie de l'appli, cache mémoire)

final class RImageCache {
    static let shared = RImageCache()
    let mem = NSCache<NSURL, UIImage>()
    let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 40 << 20, diskCapacity: 400 << 20)
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()
    func load(_ url: URL, app: SubApp) async -> UIImage? {
        if let i = mem.object(forKey: url as NSURL) { return i }
        var r = URLRequest(url: url)
        if url.host == app.host, let c = Hub.cookie(app.id) { r.setValue("\(app.cookieName)=\(c)", forHTTPHeaderField: "Cookie") }
        guard let (d, _) = try? await session.data(for: r), let img = UIImage(data: d) else { return nil }
        let thumb = await img.byPreparingForDisplay() ?? img
        mem.setObject(thumb, forKey: url as NSURL)
        return thumb
    }
}

struct RImage: View {
    let app: SubApp
    let src: String?
    var fit = false
    @State private var img: UIImage?
    var url: URL? {
        guard let s = src, !s.isEmpty else { return nil }
        return s.hasPrefix("/") ? URL(string: app.server + s) : URL(string: s)
    }
    var body: some View {
        ZStack {
            if let img {
                Image(uiImage: img).resizable().aspectRatio(contentMode: fit ? .fit : .fill).transition(.opacity)
            } else {
                Rectangle().fill(S.card2)
            }
        }
        .task(id: src) {
            guard let url else { return }
            if let i = RImageCache.shared.mem.object(forKey: url as NSURL) { img = i; return }
            let i = await RImageCache.shared.load(url, app: app)
            withAnimation(.easeOut(duration: 0.2)) { img = i }
        }
    }
}

/// Visionneuse plein écran (pincer pour zoomer, glisser vers le bas pour fermer).
struct ZoomViewer: View {
    let app: SubApp
    let images: [String]
    @State var index: Int
    @Environment(\.dismiss) var dismiss
    @State private var drag: CGFloat = 0
    var body: some View {
        TabView(selection: $index) {
            ForEach(images.indices, id: \.self) { i in
                ZoomableImage(app: app, src: images[i]).tag(i)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: images.count > 1 ? .automatic : .never))
        .offset(y: drag)
        .background(Color.black.opacity(1 - min(abs(drag) / 400, 0.6)).ignoresSafeArea())
        .gesture(DragGesture().onChanged { drag = max($0.translation.height, 0) }
            .onEnded { if $0.translation.height > 120 { dismiss() } else { withAnimation(.spring) { drag = 0 } } })
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Lc("x", size: 18).foregroundStyle(.white).padding(10).background(.ultraThinMaterial, in: Circle()) }
                .padding()
        }
    }
}

struct ZoomableImage: View {
    let app: SubApp
    let src: String
    @State private var scale: CGFloat = 1
    @State private var last: CGFloat = 1
    var body: some View {
        RImage(app: app, src: src, fit: true)
            .scaleEffect(scale)
            .gesture(MagnifyGesture().onChanged { scale = max(1, last * $0.magnification) }.onEnded { _ in last = scale })
            .onTapGesture(count: 2) { withAnimation(.spring) { scale = scale > 1 ? 1 : 2.5; last = scale } }
    }
}

struct ZoomItem: Identifiable { let id = UUID(); let images: [String]; let index: Int }

// MARK: - Briques

enum NativeBrick {
    static let types: Set<String> = ["grille", "conversations", "galerie", "entete", "pilules", "infos"]
}

struct NativeBrickView: View {
    let app: SubApp
    let b: J
    let act: (J) -> Void
    @State private var zoom: ZoomItem?

    var body: some View {
        content.fullScreenCover(item: $zoom) { z in ZoomViewer(app: app, images: z.images, index: z.index) }
    }

    func open(_ it: J) { if it["ouvre"].exists || it["appel"].exists { haptic(); act(it) } }

    @ViewBuilder var content: some View {
        switch b["type"].str {
        case "grille":
            let n = max(b["colonnes"].int ?? 3, 1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: n), spacing: 2) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    Button { open(it) } label: {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                            .overlay { RImage(app: app, src: it["image"].str) }
                            .overlay(alignment: .bottom) {
                                HStack(spacing: 4) {
                                    if it["point"].bool == true { Circle().fill(S.ok).frame(width: 7, height: 7) }
                                    Text(it["titre"].str ?? "").font(.caption.weight(.semibold)).lineLimit(1)
                                    Spacer(minLength: 2)
                                    if let d = it["detail"].str { Text(d).font(.caption2).opacity(0.85) }
                                }
                                .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 5)
                                .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
                            }
                            .clipped().contentShape(Rectangle())
                    }
                    .buttonStyle(RPressStyle())
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        case "conversations":
            LazyVStack(spacing: 0) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    let unread = it["non_lus"].int ?? 0
                    Button { open(it) } label: {
                        HStack(spacing: 12) {
                            RImage(app: app, src: it["image"].str).frame(width: 52, height: 52).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(it["titre"].str ?? "").font(.body.weight(unread > 0 ? .semibold : .regular)).lineLimit(1)
                                    Spacer(minLength: 6)
                                    Text(it["heure"].str ?? "").font(.footnote).foregroundStyle(unread > 0 ? Color.accentColor : S.text2)
                                }
                                HStack {
                                    Text(it["apercu"].str ?? "").font(.subheadline).foregroundStyle(S.text2).lineLimit(2)
                                    Spacer(minLength: 6)
                                    if unread > 0 {
                                        Text("\(unread)").font(.caption2.weight(.bold)).foregroundStyle(.white)
                                            .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20).background(Color.accentColor, in: Capsule())
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9).contentShape(Rectangle())
                    }
                    .buttonStyle(RPressStyle())
                    if i < b["items"].arr.count - 1 { Divider().padding(.leading, 78) }
                }
            }
            .background(S.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        case "galerie":
            let imgs = b["images"].arr.compactMap(\.str)
            if !imgs.isEmpty {
                TabView {
                    ForEach(imgs.indices, id: \.self) { i in
                        RImage(app: app, src: imgs[i]).onTapGesture { zoom = ZoomItem(images: imgs, index: i) }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: imgs.count > 1 ? .automatic : .never))
                .aspectRatio(0.85, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        case "entete":
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(b["titre"].str ?? "").font(.largeTitle.bold())
                    if let s = b["sous_titre"].str { Text(s).font(.title3).foregroundStyle(S.text2) }
                }
                if let t = b["texte"].str, !t.isEmpty { Text(t).font(.body).foregroundStyle(S.text).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.horizontal, 4)
        case "pilules":
            FlowLayout(spacing: 6) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    Button { open(it) } label: {
                        Text(it["texte"].str ?? "").font(.subheadline).padding(.horizontal, 12).padding(.vertical, 6)
                            .background(S.card2, in: Capsule()).foregroundStyle(S.text)
                    }.buttonStyle(RPressStyle())
                }
            }
        case "infos":
            VStack(spacing: 0) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    HStack(alignment: .top) {
                        Text(it[0].str ?? "").foregroundStyle(S.text2)
                        Spacer(minLength: 12)
                        Text(it[1].str ?? "").multilineTextAlignment(.trailing)
                    }
                    .font(.subheadline).padding(.horizontal, 14).padding(.vertical, 11)
                    if i < b["items"].arr.count - 1 { Divider().padding(.leading, 14) }
                }
            }
            .background(S.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        default:
            EmptyView()
        }
    }
}

struct RPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Fil de discussion

struct ChatMessage: Identifiable, Equatable {
    let id: String
    let moi: Bool
    let texte: String?
    let image: String?
    let heure: String?
    let jour: String?
    var envoi = false
    init(_ j: J, _ i: Int) {
        id = j["id"].str ?? "i\(i)"; moi = j["moi"].bool ?? false; texte = j["texte"].str
        image = j["image"].str; heure = j["heure"].str; jour = j["jour"].str
    }
    init(local t: String) { id = "local-\(UUID())"; moi = true; texte = t; image = nil; heure = nil; jour = nil; envoi = true }
}

struct ChatScreen: View {
    let app: SubApp
    let path: String
    let push: (String) -> Void
    let flash: (String) -> Void
    let expired: () -> Void
    var initial = J(nil)

    @State private var screen = J(nil)
    @State private var messages: [ChatMessage] = []
    @State private var draft = ""
    @State private var mark: String?
    @State private var zoom: ZoomItem?
    @State private var error: String?
    @FocusState private var focused: Bool
    @State private var pick: PhotosPickerItem?
    @State private var showPicker = false
    @State private var showGallery = false
    @State private var sending = false
    var api: API { API(app: app) }
    var fil: J { screen["fil"] }
    var img: J { fil["envoi"]["image"] }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array(messages.enumerated()), id: \.element.id) { i, m in
                        if let d = m.jour, d != (i > 0 ? messages[i - 1].jour : nil) {
                            Text(d).font(.caption.weight(.semibold)).foregroundStyle(S.text2).padding(.vertical, 10)
                        }
                        bubble(m, last: i == messages.count - 1 || messages[i + 1].moi != m.moi)
                    }
                    if messages.isEmpty, screen.exists {
                        Text(error ?? "Aucun message").font(.subheadline).foregroundStyle(S.text2).padding(40)
                    } else if !screen.exists { ProgressView().padding(40) }
                    Color.clear.frame(height: 1).id("fin")
                }
                .padding(.horizontal, 12).padding(.top, 8)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("fin", anchor: .bottom) } }
            .onChange(of: focused) { if focused { Task { try? await Task.sleep(nanoseconds: 300_000_000); withAnimation { proxy.scrollTo("fin", anchor: .bottom) } } } }
            .safeAreaInset(edge: .bottom) { if fil["envoi"].exists { composer } }
        }
        .background(S.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button { if let p = fil["ouvre"].str { haptic(); push(p) } } label: {
                    HStack(spacing: 8) {
                        if fil["avatar"].exists { RImage(app: app, src: fil["avatar"].str).frame(width: 30, height: 30).clipShape(Circle()) }
                        Text(screen["titre"].str ?? "").font(.headline).foregroundStyle(S.text).lineLimit(1)
                    }
                }.buttonStyle(.plain)
            }
        }
        .fullScreenCover(item: $zoom) { z in ZoomViewer(app: app, images: z.images, index: z.index) }
        .photosPicker(isPresented: $showPicker, selection: $pick, matching: .images)
        .onChange(of: pick) { if let p = pick { pick = nil; Task { await sendPicked(p) } } }
        .sheet(isPresented: $showGallery) {
            RemoteGallery(app: app, path: img["galerie"].str ?? "", title: img["nom_galerie"].str ?? "Galerie") { id in
                showGallery = false; sendImage(["media_id": id])
            }
        }
        .task(id: path) {
            if initial.exists { apply(initial) } else { await load() }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                await poll()
            }
        }
    }

    func bubble(_ m: ChatMessage, last: Bool) -> some View {
        HStack {
            if m.moi { Spacer(minLength: 50) }
            VStack(alignment: m.moi ? .trailing : .leading, spacing: 2) {
                if let img = m.image {
                    RImage(app: app, src: img).frame(width: 210, height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .onTapGesture { zoom = ZoomItem(images: [img], index: 0) }
                }
                if let t = m.texte, !t.isEmpty {
                    Text(t).font(.body).textSelection(.enabled)
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .foregroundStyle(m.moi ? .white : S.text)
                        .background(m.moi ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(S.card),
                                    in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                        .opacity(m.envoi ? 0.6 : 1)
                }
                if last, let h = m.heure { Text(h).font(.caption2).foregroundStyle(S.text3).padding(.horizontal, 6).padding(.bottom, 6) }
            }
            if !m.moi { Spacer(minLength: 50) }
        }
        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
    }

    var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if img.exists {
                Menu {
                    Button { showPicker = true } label: { Label { Text("Photothèque") } icon: { Lc("image") } }
                    if img["galerie"].exists {
                        Button { showGallery = true } label: { Label { Text(img["nom_galerie"].str ?? "Galerie") } icon: { Lc("images") } }
                    }
                } label: {
                    Group { if sending { ProgressView() } else { Lc("plus", size: 18).foregroundStyle(S.text) } }
                        .frame(width: 36, height: 36).background(S.card, in: Circle())
                }
                .disabled(sending)
            }
            TextField("Message", text: $draft, axis: .vertical)
                .lineLimit(1...5).focused($focused)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(S.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(S.line, lineWidth: 0.5))
            Button(action: sendDraft) {
                Lc("arrow-up", size: 18).foregroundStyle(.white).frame(width: 36, height: 36)
                    .background(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.gray.opacity(0.4) : Color.accentColor, in: Circle())
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.bar)
    }

    func sendPicked(_ p: PhotosPickerItem) async {
        guard let d = try? await p.loadTransferable(type: Data.self), let ui = UIImage(data: d) else { flash("Image illisible"); return }
        let k = min(1, 2048 / max(ui.size.width, ui.size.height))
        let size = CGSize(width: (ui.size.width * k).rounded(), height: (ui.size.height * k).rounded())
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let jpg = UIGraphicsImageRenderer(size: size, format: fmt).jpegData(withCompressionQuality: 0.88) { _ in ui.draw(in: CGRect(origin: .zero, size: size)) }
        sendImage(["data": jpg.base64EncodedString()])
    }

    func sendImage(_ extra: [String: Any]) {
        var body = (fil["envoi"]["corps"].v as? [String: Any]) ?? [:]
        extra.forEach { body[$0.key] = $0.value }
        sending = true; haptic(.light)
        Task {
            defer { sending = false }
            do {
                let r = try await api.call(img["chemin"].str ?? path, method: "POST", body: body, timeout: 90)
                if r["fil"].exists { apply(r) } else { await load() }
            } catch APIError.unauthorized { expired() }
            catch { flash("Envoi de l'image impossible : \(error.localizedDescription)") }
        }
    }

    func apply(_ j: J) {
        screen = j
        let list = j["fil"]["messages"].arr.enumerated().map { ChatMessage($0.element, $0.offset) }
        let pending = messages.filter { m in m.envoi && !list.contains { $0.moi && $0.texte == m.texte } }
        withAnimation(.easeOut(duration: 0.2)) { messages = list + pending }
    }

    func load() async {
        do { apply(try await api.get(path)); error = nil }
        catch APIError.unauthorized { expired() }
        catch { self.error = error.localizedDescription; if !screen.exists { screen = J([:]) } }
    }

    /// Sonde l'empreinte `live` (peu coûteuse) et ne recharge le fil que si elle change.
    func poll() async {
        guard let live = fil["live"].str else { await load(); return }
        var r = api.request(live)
        r.setValue("text/plain", forHTTPHeaderField: "Accept")
        guard let (d, _) = try? await api.session.data(for: r), let v = String(data: d, encoding: .utf8) else { return }
        if mark == nil { mark = v; return }
        if v != mark { mark = v; await load(); haptic(.soft) }
    }

    func sendDraft() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        draft = ""
        haptic(.light)
        withAnimation(.easeOut(duration: 0.2)) { messages.append(ChatMessage(local: t)) }
        let e = fil["envoi"]
        var body = (e["corps"].v as? [String: Any]) ?? [:]
        body[e["champ"].str ?? "texte"] = t
        Task {
            do {
                let r = try await api.call(e["chemin"].str ?? path, method: e["methode"].str ?? "POST", body: body)
                if r["fil"].exists { apply(r) } else { await load() }
            } catch APIError.unauthorized { expired() }
            catch {
                flash("Envoi impossible : \(error.localizedDescription)")
                messages.removeAll { $0.envoi && $0.texte == t }
                draft = t
            }
        }
    }
}

/// Feuille de choix dans une galerie distante ({ "images": [{ "id", "url" }] }).
struct RemoteGallery: View {
    let app: SubApp
    let path: String
    let title: String
    let choose: (String) -> Void
    @State private var items: [J] = []
    @State private var loaded = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                if loaded && items.isEmpty { Text("Aucune photo").foregroundStyle(S.text2).padding(40) }
                else if !loaded { ProgressView().padding(40) }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                        Button { if let id = it["id"].str { haptic(); choose(id) } } label: {
                            Color.clear.aspectRatio(1, contentMode: .fit)
                                .overlay(RImage(app: app, src: it["url"].str))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }.buttonStyle(.plain)
                    }
                }.padding(3)
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .task { items = (try? await API(app: app).get(path))?["images"].arr ?? []; loaded = true }
        }
    }
}
