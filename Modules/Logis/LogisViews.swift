import SwiftUI

/// Couleurs de l'interface web de Logis (public/css/logis.css).
enum LT {
    static let app = Color(hex: 0xe8833a)
    static let bg = Color.dyn(0x000000, 0xf4f1ec)
    static let card = Color.dyn(0x1c1c1e, 0xffffff)
    static let card2 = Color.dyn(0x2c2c2e, 0xf7f5f1)
    static let light = Color(hex: 0xffc24b)
}

extension View {
    func logisCard(_ p: CGFloat = 14, radius: CGFloat = 20) -> some View {
        padding(p).frame(maxWidth: .infinity, alignment: .leading)
            .background(LT.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
    }
    func logisBackground() -> some View { background(LT.bg.ignoresSafeArea()) }
}

struct LogisModule: View {
    @StateObject var store = LogisStore()
    @Environment(\.scenePhase) var phase

    var body: some View {
        SessionGate(app: .logis, ready: store.loggedIn) { store.didLogin($0) } content: {
            TabView {
                NavigationStack { LogisHome() }
                    .tabItem { Label { Text("Accueil") } icon: { Image("house") } }
                NavigationStack { ScenesView() }
                    .tabItem { Label { Text("Scènes") } icon: { Image("sparkles") } }
                NavigationStack { AutomationsView() }
                    .tabItem { Label { Text("Autos") } icon: { Image("workflow") } }
                NavigationStack { LogisMore() }
                    .tabItem { Label { Text("Plus") } icon: { Image("ellipsis") } }
            }
            .tint(LT.app)
        }
        .environmentObject(store)
        .onAppear { store.start() }
        .onDisappear { store.stop() }
        .onChange(of: phase) { _, p in if p == .active { store.start() } else if p == .background { store.stop() } }
        .overlay(alignment: .bottom) { ToastView(text: store.toast) }
    }
}

struct ToastView: View {
    let text: String?
    var body: some View {
        Group {
            if let t = text {
                Text(t).font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: text)
    }
}

struct LogisHome: View {
    @EnvironmentObject var store: LogisStore

    var roomsByFloor: [(String, [J])] {
        let fl = store.floors.sorted { ($0["level"].dbl ?? 0) > ($1["level"].dbl ?? 0) }
        var out: [(String, [J])] = fl.map { f in (f["name"].str ?? "", store.rooms.filter { $0["floor_id"].str == f["id"].str }) }
        let orphan = store.rooms.filter { r in !fl.contains { $0["id"].str == r["floor_id"].str } }
        if !orphan.isEmpty { out.append((fl.isEmpty ? "" : "Autres", orphan)) }
        return out.filter { !$0.1.isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 10) {
                    stat("lightbulb", "\(store.lightsOn)", store.lightsOn > 1 ? "lumières" : "lumière", S.warn)
                    stat(store.live ? "radio" : "wifi-off", store.live ? "Direct" : "Hors ligne", "état", store.live ? S.ok : S.text3)
                }
                if !store.scenes.isEmpty {
                    section("Scènes")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(store.scenes.indices, id: \.self) { i in
                                let sc = store.scenes[i]
                                Button { store.activate(sc) } label: {
                                    HStack(spacing: 8) {
                                        Lci(name: sc["icon"].str, fallback: "sparkles", size: 16).foregroundStyle(LT.app)
                                        Text(sc["name"].str ?? "").font(.subheadline.weight(.medium)).foregroundStyle(S.text)
                                    }
                                    .padding(.horizontal, 14).padding(.vertical, 10)
                                    .background(LT.card, in: Capsule())
                                    .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 4)
                    }
                    .padding(.horizontal, -16)
                }
                ForEach(roomsByFloor, id: \.0) { floor, rooms in
                    if !floor.isEmpty { section(floor) }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(rooms.indices, id: \.self) { i in
                            let r = rooms[i]
                            NavigationLink { RoomView(room: r) } label: { RoomCard(room: r) }.buttonStyle(PressStyle())
                        }
                    }
                }
                if !store.loaded { ProgressView().frame(maxWidth: .infinity).padding(40) }
            }
            .padding(16)
        }
        .refreshable { await store.load() }
        .logisBackground()
        .navigationTitle("Maison")
    }

    func section(_ t: String) -> some View {
        Text(t).font(.title3.bold()).foregroundStyle(S.text).padding(.horizontal, 4)
    }
    func stat(_ icon: String, _ v: String, _ l: String, _ c: Color) -> some View {
        HStack(spacing: 10) {
            Lc(icon, size: 20).foregroundStyle(c)
            VStack(alignment: .leading, spacing: 0) {
                Text(v).font(.headline).foregroundStyle(S.text)
                Text(l).font(.caption).foregroundStyle(S.text2)
            }
        }
        .logisCard(14)
    }
}

struct RoomCard: View {
    @EnvironmentObject var store: LogisStore
    let room: J
    var body: some View {
        let id = room["id"].str ?? ""
        let on = store.lightsOn(room: id)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Lci(name: room["icon"].str, fallback: "door-closed", size: 22).foregroundStyle(on > 0 ? LT.light : LT.app)
                Spacer()
                if let t = store.temperature(room: id) { Text("\(Fmt.num(t, 1))°").font(.subheadline.weight(.semibold)).foregroundStyle(S.text2) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(room["name"].str ?? "").font(.headline).foregroundStyle(S.text).lineLimit(1)
                Text(on > 0 ? "\(on) allumée\(on > 1 ? "s" : "")" : "\(store.entities(in: id).count) fonctions")
                    .font(.caption).foregroundStyle(S.text2)
            }
        }
        .logisCard(14)
    }
}

struct RoomView: View {
    @EnvironmentObject var store: LogisStore
    let room: J
    var body: some View {
        let id = room["id"].str ?? ""
        let roomScenes = store.scenes.filter { $0["room_id"].str == id }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.lightsOn(room: id) > 0 {
                    Button {
                        haptic(.medium)
                        Task { try? await store.api.post("/api/command", ["room": id, "domain": "light", "action": "turn_off"]) }
                    } label: {
                        Label { Text("Tout éteindre") } icon: { Lc("power", size: 16) }.frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                }
                if !roomScenes.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(roomScenes.indices, id: \.self) { i in
                            Button(roomScenes[i]["name"].str ?? "") { store.activate(roomScenes[i]) }.buttonStyle(.bordered)
                        }
                    }
                }
                TileGrid(entities: store.entities(in: id))
            }
            .padding(16)
        }
        .logisBackground()
        .navigationTitle(room["name"].str ?? "")
    }
}

struct TileGrid: View {
    @EnvironmentObject var store: LogisStore
    let entities: [LEntity]
    @State private var detail: LEntity?
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(entities) { e in Tile(e: e) { detail = e } }
        }
        .sheet(item: $detail) { EntitySheet(e: $0).environmentObject(store).presentationDetents([.medium]) }
    }
}

struct Tile: View {
    @EnvironmentObject var store: LogisStore
    let e: LEntity
    let open: () -> Void
    var body: some View {
        let s = store.states[e.id]
        let on = LogisUI.isOn(e, s)
        let off = LogisUI.unavailable(s)
        let light = on && e.domain == "light"
        let c = light ? LT.light : LT.app
        Button {
            if !LogisUI.tap(e, s, store) { open() }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    Circle().fill(on ? c : LT.card2).frame(width: 38, height: 38)
                        .shadow(color: light ? c.opacity(0.55) : .clear, radius: 12, y: 4)
                    Lci(name: e.icon, fallback: LogisUI.icon(e), size: 18)
                        .foregroundStyle(on ? (light ? Color(hex: 0x3a2a12) : .white) : S.text2)
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(S.text).lineLimit(2).multilineTextAlignment(.leading)
                    Text(LogisUI.stateText(e, s)).font(.system(size: 12.5)).foregroundStyle(S.text2).lineLimit(1).monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
            .padding(13)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(LT.card)
                if light {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(LinearGradient(colors: [c.opacity(0.34), c.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                } else if on {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).fill(c.opacity(0.13))
                }
            }
            .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
            .opacity(off ? 0.5 : 1)
        }
        .buttonStyle(PressStyle())
        .contextMenu { Button { open() } label: { Label { Text("Détails") } icon: { Lc("sliders-horizontal") } } }
    }
}

// MARK: - Onglets Scènes, Autos, Plus

struct ScenesView: View {
    @EnvironmentObject var store: LogisStore
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(store.scenes.indices, id: \.self) { i in
                    let sc = store.scenes[i]
                    Button { store.activate(sc) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            ZStack {
                                Circle().fill(LT.app.opacity(0.15)).frame(width: 38, height: 38)
                                Lci(name: sc["icon"].str, fallback: "sparkles", size: 18).foregroundStyle(LT.app)
                            }
                            Spacer(minLength: 0)
                            Text(sc["name"].str ?? "").font(.system(size: 14, weight: .semibold)).foregroundStyle(S.text).lineLimit(2)
                            Text(store.rooms.first { $0["id"].str == sc["room_id"].str }?["name"].str ?? "Toute la maison")
                                .font(.system(size: 12.5)).foregroundStyle(S.text2).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
                        .logisCard(13)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(16)
        }
        .refreshable { await store.load() }
        .logisBackground()
        .navigationTitle("Scènes")
    }
}

struct AutomationsView: View {
    @EnvironmentObject var store: LogisStore
    @State private var autos: [J] = []
    var body: some View {
        List {
            ForEach(autos.indices, id: \.self) { i in
                let a = autos[i]
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill((a["enabled"].bool ?? true) ? LT.app.opacity(0.15) : LT.card2).frame(width: 36, height: 36)
                        Lci(name: a["icon"].str, fallback: "workflow", size: 17).foregroundStyle((a["enabled"].bool ?? true) ? LT.app : S.text3)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a["name"].str ?? "").font(.subheadline.weight(.semibold))
                        Text(a["last_run"].dbl.map { "Dernière : " + Fmt.ago(Fmt.epoch($0 / 1000)) } ?? ((a["enabled"].bool ?? true) ? "Active" : "Désactivée"))
                            .font(.caption).foregroundStyle(S.text2)
                    }
                    Spacer()
                    Button {
                        haptic(.medium)
                        Task {
                            do { try await store.api.post("/api/automations/\(a["id"].str ?? "")/run"); store.flash("\(a["name"].str ?? "") lancée") }
                            catch { store.handle(error) }
                        }
                    } label: { Lc("play", size: 15).frame(width: 34, height: 34).background(LT.card2, in: Circle()) }
                    .buttonStyle(.plain).foregroundStyle(LT.app)
                }
                .listRowBackground(LT.card)
            }
        }
        .scrollContentBackground(.hidden)
        .logisBackground()
        .navigationTitle("Automatisations")
        .refreshable { await load() }
        .task { await load() }
    }
    func load() async {
        do { autos = try await store.api.get("/api/automations").arr.sorted { ($0["name"].str ?? "") < ($1["name"].str ?? "") } }
        catch { store.handle(error) }
    }
}

struct LogisMore: View {
    @EnvironmentObject var store: LogisStore
    var body: some View {
        List {
            Section {
                Button { haptic(); HubState.shared.close() } label: { row("layout-grid", "Lamas Hub", "Revenir aux applis", S.text2) }
            }
            Section {
                let loose = store.entities(in: nil)
                NavigationLink {
                    ScrollView { TileGrid(entities: loose).padding(16) }.logisBackground().navigationTitle("Sans pièce")
                } label: { row("box", "Sans pièce", "\(loose.count) fonctions", LT.app) }
                row(store.live ? "radio" : "wifi-off", store.live ? "En direct" : "Hors ligne", "Flux des états", store.live ? S.ok : S.text3)
            }
            Section {
                if let n = store.name { row("user", n, SubApp.logis.host, S.text2) }
            }
        }
        .scrollContentBackground(.hidden)
        .logisBackground()
        .navigationTitle("Plus")
    }
    func row(_ icon: String, _ t: String, _ sub: String, _ c: Color) -> some View {
        HStack(spacing: 12) {
            Lc(icon, size: 18).foregroundStyle(c).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(t).foregroundStyle(S.text)
                Text(sub).font(.caption).foregroundStyle(S.text2)
            }
        }
        .listRowBackground(LT.card)
    }
}

struct EntitySheet: View {
    @EnvironmentObject var store: LogisStore
    let e: LEntity
    @State private var level: Double = 0

    var body: some View {
        let s = store.states[e.id]
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Lci(name: e.icon, fallback: LogisUI.icon(e), size: 34).foregroundStyle(Color.accentColor)
                Text(e.name).font(.title3.bold())
                Text(LogisUI.stateText(e, s)).foregroundStyle(S.text2).monospacedDigit()
            }
            .padding(.top, 24)
            controls(s)
            Spacer()
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .logisBackground()
        .onAppear { level = s?.attrs["brightness"].dbl ?? s?.attrs["position"].dbl ?? 0 }
    }

    @ViewBuilder func controls(_ s: LState?) -> some View {
        switch e.domain {
        case "light":
            if e.caps["brightness"].bool ?? true {
                slider("sun", "Luminosité") { store.cmd(e.id, $0 == 0 ? "turn_off" : "turn_on", $0 == 0 ? [:] : ["brightness": Int($0)]) }
            }
            onOff()
        case "cover":
            slider("blinds", "Position") { store.cmd(e.id, "set_position", ["position": Int($0)]) }
            HStack(spacing: 10) {
                big("Ouvrir", "chevron-up") { store.cmd(e.id, "open") }
                big("Stop", "square") { store.cmd(e.id, "stop") }
                big("Fermer", "chevron-down") { store.cmd(e.id, "close") }
            }
        case "climate":
            let t = s?.attrs["temperature"].dbl ?? s?.attrs["target"].dbl ?? 20
            HStack(spacing: 24) {
                round("minus") { store.cmd(e.id, "set", ["temperature": t - 0.5]) }
                Text("\(Fmt.num(t, 1))°").font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                round("plus") { store.cmd(e.id, "set", ["temperature": t + 0.5]) }
            }
        case "lock":
            HStack(spacing: 10) {
                big("Verrouiller", "lock") { store.cmd(e.id, "lock") }
                big("Ouvrir", "lock-open") { store.cmd(e.id, "unlock") }
            }
        case "media":
            HStack(spacing: 10) {
                big("", "skip-back") { store.cmd(e.id, "previous") }
                big("", s?.state == "playing" ? "pause" : "play") { store.cmd(e.id, s?.state == "playing" ? "pause" : "play") }
                big("", "skip-forward") { store.cmd(e.id, "next") }
            }
        case "button": big("Appuyer", "circle-dot") { store.cmd(e.id, "press") }
        default:
            if LogisUI.toggles.contains(e.domain) { onOff() }
        }
    }

    func onOff() -> some View {
        HStack(spacing: 10) {
            big("Allumer", "power") { store.cmd(e.id, "turn_on") }
            big("Éteindre", "power-off") { store.cmd(e.id, "turn_off") }
        }
    }
    func slider(_ icon: String, _ label: String, _ done: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Lc(icon, size: 14); Text(label); Spacer(); Text("\(Int(level)) %").monospacedDigit() }
                .font(.footnote).foregroundStyle(S.text2)
            Slider(value: $level, in: 0...100, step: 1) { editing in if !editing { done(level) } }
        }
        .logisCard(16)
    }
    func big(_ t: String, _ icon: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 6) { Lc(icon, size: 22); if !t.isEmpty { Text(t).font(.footnote.weight(.medium)) } }
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(LT.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle()).foregroundStyle(S.text)
    }
    func round(_ icon: String, _ a: @escaping () -> Void) -> some View {
        Button(action: { haptic(); a() }) { Lc(icon, size: 22).frame(width: 56, height: 56).background(LT.card, in: Circle()) }
            .foregroundStyle(S.text)
    }
}
