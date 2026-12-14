import SwiftUI
import MapKit
import Charts

// MARK: - Plus

struct MoreView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List {
            Section {
                Button { haptic(); HubState.shared.close() } label: { Row(icon: "layout-grid", title: "Lamas Hub", subtitle: "Revenir aux applis", tone: T.text2) }
                    .listRowBackground(T.surface)
            }
            Section {
                link("Essence", "fuel", "Niveau, conso, pleins") { FuelView() }
                link("Entretien", "wrench", "Échéances et carnet") { MaintenanceView() }
                link("Parking", "square-parking", "Où est garée la voiture") { ParkingView() }
            }
            Section {
                link("Relais", "toggle-right", "Feux et sorties", tone: T.info) { RelaysView() }
                link("Ambiance", "sparkles", "LED intérieures", tone: T.info) { AmbianceView() }
                link("Musique", "music", "Lecture, file d'attente", tone: T.info) { MusicView() }
            }
            Section {
                link("Réglages", "palette", Shared.host, tone: T.text2) { SettingsView() }
            }
        }
        .cliosList()
        .navigationTitle("Plus")
    }

    func link<D: View>(_ t: String, _ i: String, _ s: String, tone: Color = T.accent, @ViewBuilder _ d: @escaping () -> D) -> some View {
        NavigationLink { d() } label: { Row(icon: i, title: t, subtitle: s, tone: tone) }.listRowBackground(T.surface)
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List {
            Section("Serveur") { Text(Shared.server).foregroundStyle(T.text2).listRowBackground(T.surface) }
            Section {
                Button(role: .destructive) { HubState.shared.signOut() } label: { Row(icon: "log-out", title: "Se déconnecter de Lamas", tone: T.danger) }
                    .listRowBackground(T.surface)
            }
            Section { Text("CliOS \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.footnote).foregroundStyle(T.text3) }
                .listRowBackground(Color.clear)
        }
        .cliosList()
        .navigationTitle("Réglages")
    }
}

// MARK: - Essence

struct FuelView: View {
    @EnvironmentObject var store: Store
    @State private var s = J(nil)

    var body: some View {
        Screen {
            if s.exists {
                Card {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Fmt.num(s["fuel_pct"].dbl ?? store.fuel)).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("%").foregroundStyle(T.text3)
                        Spacer()
                        Text("\(Fmt.num(s["liters_left"].dbl, 1)) L / \(Fmt.num(s["tank_l"].dbl)) L").foregroundStyle(T.text2)
                    }
                    .foregroundStyle(T.text)
                    GeometryReader { g in
                        let pct = min(max((s["fuel_pct"].dbl ?? 0) / 100, 0), 1)
                        ZStack(alignment: .leading) {
                            Capsule().fill(T.surface3)
                            Capsule().fill(pct < 0.15 ? AnyShapeStyle(T.danger) : AnyShapeStyle(T.grad)).frame(width: g.size.width * pct)
                        }
                    }
                    .frame(height: 10)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    Stat(label: "Autonomie", value: Fmt.num(s["range_real_km"].dbl), unit: "km", icon: "route")
                    Stat(label: "Conso réelle", value: Fmt.num(s["real_l100"].dbl, 1), unit: "L/100", icon: "fuel", tone: T.info)
                    Stat(label: "Constructeur", value: Fmt.num(s["maker_l100"].dbl, 1), unit: "L/100", icon: "gauge", tone: T.text2)
                    Stat(label: "Distance suivie", value: Fmt.num(s["total_km"].dbl), unit: "km", icon: "activity", tone: T.text2)
                }
                let series = Array(s["level_series"].arr.suffix(120))
                if series.count > 2 {
                    Card {
                        SectionTitle(text: "Niveau", icon: "activity")
                        Chart(series.indices, id: \.self) { i in
                            AreaMark(x: .value("i", i), y: .value("%", series[i]["pct"].dbl ?? 0))
                                .foregroundStyle(T.accent.opacity(0.18)).interpolationMethod(.monotone)
                            LineMark(x: .value("i", i), y: .value("%", series[i]["pct"].dbl ?? 0))
                                .foregroundStyle(T.accent).interpolationMethod(.monotone)
                        }
                        .chartXAxis(.hidden).chartYScale(domain: 0...100)
                        .frame(height: 150)
                    }
                }
                let refuels = s["refuels"].arr.reversed().prefix(8)
                if !refuels.isEmpty {
                    Card {
                        SectionTitle(text: "Pleins", icon: "fuel")
                        ForEach(Array(refuels.enumerated()), id: \.offset) { _, r in
                            Row(icon: "fuel", title: "+\(Fmt.num(r["liters"].dbl, 1)) L",
                                subtitle: "\(Fmt.num(r["before"].dbl)) % → \(Fmt.num(r["after"].dbl)) %",
                                trailing: Fmt.date(Fmt.local(r["ts"].str), "d MMM"))
                        }
                    }
                }
                let trips = s["trips"].arr.reversed().prefix(10)
                if !trips.isEmpty {
                    Card {
                        SectionTitle(text: "Conso par trajet", icon: "route")
                        ForEach(Array(trips.enumerated()), id: \.offset) { _, t in
                            Row(icon: "route", title: "\(t["from"].str ?? "?") → \(t["to"].str ?? "?")",
                                subtitle: "\(Fmt.num(t["km"].dbl, 1)) km · \(Fmt.date(Fmt.local(t["start"].str), "d MMM HH:mm"))",
                                trailing: "\(Fmt.num(t["l100"].dbl, 1)) L", tone: (t["plausible"].bool ?? true) ? T.accent : T.text3)
                        }
                    }
                }
            } else { ProgressView().padding(.top, 60) }
        }
        .navigationTitle("Essence")
        .refreshable { await load() }
        .task { await load() }
    }

    func load() async {
        do { s = try await API.shared.get("/api/fuel/stats") } catch { store.handle(error) }
    }
}

// MARK: - Entretien

struct MaintenanceView: View {
    @EnvironmentObject var store: Store
    @State private var o = J(nil)

    func tone(_ status: String?) -> Color {
        switch status {
        case "overdue": return T.danger
        case "soon": return T.warn
        case "ok": return T.ok
        default: return T.text3
        }
    }
    func icon(_ cat: String?) -> String {
        switch cat {
        case "moteur": return "wrench"
        case "liquides": return "droplets"
        case "electrique": return "battery"
        case "freinage": return "circle-alert"
        case "pneus": return "car"
        case "administratif": return "calendar"
        case "confort": return "sun"
        default: return "wrench"
        }
    }

    var body: some View {
        List {
            if o.exists {
                Section {
                    let v = o["vehicle"]
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(v["model"].str ?? "Clio") · \(v["name"].str ?? "")").font(.headline).foregroundStyle(T.text)
                        Text("\(v["engine"].str ?? "") · \(v["plate"].str ?? "")").font(.caption).foregroundStyle(T.text3)
                    }
                    .listRowBackground(T.surface)
                    HStack(spacing: 10) {
                        Stat(label: "Compteur", value: Fmt.num(o["odometer"]["km"].dbl), unit: "km", icon: "gauge")
                        Stat(label: "Par jour", value: Fmt.num(o["km_per_day"]["value"].dbl), unit: "km", icon: "route", tone: T.info)
                    }
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    let s = o["summary"]
                    HStack(spacing: 8) {
                        Pill(text: "\(s["overdue"].int ?? 0) en retard", tone: T.danger)
                        Pill(text: "\(s["soon"].int ?? 0) bientôt", tone: T.warn)
                        Pill(text: "\(s["unknown"].int ?? 0) inconnus", tone: T.text3)
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                let cats = o["category_order"].arr.compactMap(\.str)
                let items = o["items"].arr.filter { $0["enabled"].bool ?? true }
                ForEach(cats, id: \.self) { c in
                    let its = items.filter { $0["category"].str == c }
                    if !its.isEmpty {
                        Section(o["categories"][c]["label"].str ?? c) {
                            ForEach(its.indices, id: \.self) { i in
                                let it = its[i]
                                Row(icon: icon(c), title: it["name"].str ?? "",
                                    subtitle: it["due_text"].str, tone: tone(it["status"].str))
                                    .listRowBackground(T.surface)
                            }
                        }
                    }
                }
            }
        }
        .cliosList()
        .overlay { if !o.exists { ProgressView() } }
        .navigationTitle("Entretien")
        .refreshable { await load() }
        .task { await load() }
    }

    func load() async {
        do { o = try await API.shared.get("/api/entretien/overview") } catch { store.handle(error) }
    }
}

// MARK: - Parking

struct ParkingView: View {
    @EnvironmentObject var store: Store
    var p: J { store.parking.exists ? store.parking : store.lastKnown["parking"] }

    var body: some View {
        Group {
            if let lat = p["lat"].dbl, let lon = p["lon"].dbl {
                let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                Map(initialPosition: .region(.init(center: c, latitudinalMeters: 600, longitudinalMeters: 600))) {
                    Annotation("Edison", coordinate: c) { CarPin() }
                    UserAnnotation()
                }
                .mapControls { MapUserLocationButton(); MapCompass() }
                .overlay(alignment: .bottom) {
                    Card {
                        Row(icon: "square-parking", title: p["city"].str ?? "Position connue",
                            subtitle: "Garée \(Fmt.ago(Fmt.epoch(p["ts"].dbl))) · \(Fmt.date(Fmt.epoch(p["ts"].dbl), "d MMM HH:mm"))")
                        Button {
                            haptic()
                            let it = MKMapItem(placemark: MKPlacemark(coordinate: c)); it.name = "Edison"
                            it.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                        } label: { Label { Text("Itinéraire à pied") } icon: { Lc("navigation", size: 16) }.frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).foregroundStyle(Color(hex: 0x1c1300))
                    }
                    .padding(14)
                }
            } else { Empty(icon: "square-parking", text: "Aucune position de stationnement connue") }
        }
        .background(T.bg.ignoresSafeArea())
        .navigationTitle("Parking").navigationBarTitleDisplayMode(.inline)
        .task { await store.refreshStatic() }
    }
}

// MARK: - Relais

struct RelaysView: View {
    @EnvironmentObject var store: Store
    @State private var on: [Int: Bool] = [:]
    @State private var busy: Set<Int> = []
    static let labels = [5: "Feu de position", 6: "Feu de stop", 7: "Clignotant gauche", 8: "Clignotant droit"]

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    hold("Gauche", 7); hold("Position", 5); hold("Stop", 6); hold("Droite", 8)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear)
            } footer: { Text("Maintenir appuyé pour activer, relâcher pour couper.") }
            Section {
                ForEach(1...10, id: \.self) { n in
                    Toggle(isOn: Binding(get: { on[n] ?? false }, set: { v in set(n, v) })) {
                        Row(icon: "toggle-right", title: "Relais \(n)", subtitle: Self.labels[n], tone: (on[n] ?? false) ? T.accent : T.text3)
                    }
                    .disabled(busy.contains(n))
                    .listRowBackground(T.surface)
                }
            } footer: { Text("L'état affiché est local : la voiture ne permet pas de le relire.") }
        }
        .cliosList()
        .disabled(!store.online)
        .overlay(alignment: .top) { if !store.online { Pill(text: "Voiture hors ligne", tone: T.warn).padding(.top, 4) } }
        .navigationTitle("Relais")
    }

    func set(_ n: Int, _ v: Bool) {
        haptic(); busy.insert(n)
        Task {
            do { try await API.shared.post("/api/relay/\(n)/set", ["state": v]); on[n] = v } catch { store.handle(error) }
            busy.remove(n)
        }
    }

    func hold(_ label: String, _ n: Int) -> some View {
        HoldButton(label: label, active: on[n] ?? false) { pressed in
            on[n] = pressed
            Task { try? await API.shared.post("/api/relay/\(n)/set", ["state": pressed]) }
        }
    }
}

struct HoldButton: View {
    let label: String
    let active: Bool
    let change: (Bool) -> Void
    @GestureState private var pressing = false
    var body: some View {
        Text(label).font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity).padding(.vertical, 18)
            .background(pressing ? AnyShapeStyle(T.accent) : AnyShapeStyle(T.surface), in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(pressing ? Color(hex: 0x1c1300) : T.text)
            .gesture(DragGesture(minimumDistance: 0).updating($pressing) { _, s, _ in s = true })
            .onChange(of: pressing) { _, p in if p { haptic(.medium) }; change(p) }
    }
}

// MARK: - Ambiance (WLED)

struct AmbianceView: View {
    @EnvironmentObject var store: Store
    @State private var state = J(nil)
    @State private var status = J(nil)
    @State private var presets: [(Int, String)] = []
    @State private var effects: [String] = []
    @State private var bri: Double = 0
    @State private var color = Color.white
    static let swatches: [UInt32] = [0xffffff, 0xffd9a0, 0xff6a00, 0xff0000, 0xff00aa, 0xaa00ff, 0x0055ff, 0x00e0ff, 0x00ff66]
    static let fxShort = [0, 1, 2, 9, 11, 38, 63, 65, 66, 101]

    var on: Bool { state["on"].bool ?? false }
    var reachable: Bool { status["reachable"].bool ?? false }

    var body: some View {
        Screen {
            Pill(text: reachable ? "Boîtier LED connecté" : "Boîtier injoignable", tone: reachable ? T.ok : T.warn)
                .frame(maxWidth: .infinity, alignment: .leading)
            Card {
                HStack {
                    Row(icon: "power", title: on ? "Allumé" : "Éteint", tone: on ? T.accent : T.text3)
                    Toggle("", isOn: Binding(get: { on }, set: { v in send(["on": v]) })).labelsHidden()
                }
                HStack(spacing: 10) {
                    Lc("sun", size: 16).foregroundStyle(T.text3)
                    Slider(value: $bri, in: 1...255) { e in if !e { send(["bri": Int(bri)]) } }
                    Text("\(Int(bri / 2.55)) %").font(.caption).monospacedDigit().foregroundStyle(T.text3).frame(width: 40)
                }
            }
            Card {
                SectionTitle(text: "Couleur", icon: "palette")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                    ForEach(Self.swatches, id: \.self) { c in
                        Button { haptic(); sendColor(c) } label: {
                            Circle().fill(Color(hex: c)).frame(width: 40, height: 40).overlay(Circle().stroke(T.line, lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                    ColorPicker("", selection: $color, supportsOpacity: false).labelsHidden()
                        .onChange(of: color) { _, c in
                            let u = UIColor(c); var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                            u.getRed(&r, green: &g, blue: &b, alpha: nil)
                            send(["seg": [["id": 0, "col": [[Int(r * 255), Int(g * 255), Int(b * 255)]]]]])
                        }
                }
            }
            if !presets.isEmpty {
                Card {
                    SectionTitle(text: "Préréglages", icon: "star")
                    FlowChips(items: presets, selected: state["ps"].int) { id in send(["ps": id]) }
                }
            }
            if !effects.isEmpty {
                Card {
                    SectionTitle(text: "Effets", icon: "sparkles")
                    let fx = state["seg"][0]["fx"].int
                    FlowChips(items: effects.indices.map { ($0, effects[$0]) }, selected: fx) { i in send(["seg": [["id": 0, "fx": i]]]) }
                }
            }
        }
        .disabled(!reachable)
        .navigationTitle("Ambiance")
        .refreshable { await load() }
        .task { await load() }
    }

    func sendColor(_ c: UInt32) {
        send(["seg": [["id": 0, "col": [[Int((c >> 16) & 255), Int((c >> 8) & 255), Int(c & 255)]]]]])
    }

    func send(_ body: [String: Any]) {
        haptic()
        Task {
            do { state = try await API.shared.post("/api/wled/state", body); sync() } catch { store.handle(error) }
        }
    }

    func sync() { if let b = state["bri"].dbl { bri = b } }

    func load() async {
        status = (try? await API.shared.get("/api/wled/status")) ?? J(nil)
        guard reachable else { return }
        do {
            state = try await API.shared.get("/api/wled/state"); sync()
            let p = try await API.shared.get("/api/wled/presets")
            presets = p.obj.compactMap { (k, v) -> (Int, String)? in
                guard let id = Int(k), id > 0, let n = v["n"].str, !n.isEmpty else { return nil }
                return (id, n)
            }.sorted { $0.0 < $1.0 }
            effects = (try await API.shared.get("/api/wled/effects")).arr.compactMap(\.str)
        } catch { store.handle(error) }
    }
}

struct FlowChips: View {
    let items: [(Int, String)]
    let selected: Int?
    let tap: (Int) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: [GridItem(.fixed(36)), GridItem(.fixed(36))], spacing: 8) {
                ForEach(items.indices, id: \.self) { i in
                    let id = items[i].0, name = items[i].1
                    Button { tap(id) } label: {
                        Text(name).font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(height: 34)
                            .background(selected == id ? AnyShapeStyle(T.accent) : AnyShapeStyle(T.surface2), in: Capsule())
                            .foregroundStyle(selected == id ? Color(hex: 0x1c1300) : T.text)
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Musique (lecteur mpv de la voiture)

struct MusicView: View {
    @EnvironmentObject var store: Store
    @State private var queue: [J] = []
    @State private var query = ""
    @State private var results: [J] = []
    @State private var searching = false

    var mpv: J { store.live["mpv"] }

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    AsyncImage(url: URL(string: mpv["thumbnail"].str ?? "")) { $0.resizable().scaledToFill() } placeholder: {
                        ZStack { T.surface2; Lc("music", size: 44).foregroundStyle(T.text3) }
                    }
                    .frame(width: 220, height: 220).clipShape(RoundedRectangle(cornerRadius: 18))
                    VStack(spacing: 3) {
                        Text(mpv["title"].str ?? "Rien en lecture").font(.headline).foregroundStyle(T.text).lineLimit(2).multilineTextAlignment(.center)
                        Text(mpv["artist"].str ?? "").font(.subheadline).foregroundStyle(T.text2)
                    }
                    HStack(spacing: 36) {
                        ctl("skip-back", "prev")
                        Button { haptic(); store.run { try await API.shared.post("/api/mpv/pause") } } label: {
                            ZStack { Circle().fill(T.accent).frame(width: 64, height: 64)
                                Lc(mpv["isPaused"].bool == false ? "pause" : "play", size: 26).foregroundStyle(Color(hex: 0x1c1300)) }
                        }.buttonStyle(.plain)
                        ctl("skip-forward", "next")
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }
            Section("Rechercher") {
                HStack {
                    Lc("search", size: 16).foregroundStyle(T.text3)
                    TextField("Titre, artiste…", text: $query).submitLabel(.search).onSubmit { Task { await search() } }
                    if searching { ProgressView().controlSize(.small) }
                }
                .listRowBackground(T.surface)
                ForEach(results.indices, id: \.self) { i in track(results[i], queued: false) }
            }
            if !queue.isEmpty {
                Section {
                    ForEach(queue.indices, id: \.self) { i in
                        Button { haptic(); store.run { try await API.shared.post("/api/mpv/play-index", ["index": i]) } } label: {
                            Row(icon: "music", title: queue[i]["name"].str ?? queue[i]["title"].str ?? "Titre", subtitle: queue[i]["artist"].str, tone: T.text2)
                        }
                        .buttonStyle(.plain).listRowBackground(T.surface)
                        .swipeActions {
                            Button(role: .destructive) { store.run { try await API.shared.call("/api/mpv/queue/\(i)", method: "DELETE"); await loadQueue() } } label: { Image("trash-2") }
                        }
                    }
                } header: {
                    HStack {
                        Text("File d'attente")
                        Spacer()
                        Button("Vider") { store.run { try await API.shared.call("/api/mpv/queue", method: "DELETE"); await loadQueue() } }.font(.caption)
                    }
                }
            }
        }
        .cliosList()
        .disabled(!store.online)
        .navigationTitle("Musique")
        .refreshable { await loadQueue() }
        .task { await loadQueue() }
    }

    func ctl(_ icon: String, _ a: String) -> some View {
        Button { haptic(); store.run { try await API.shared.post("/api/mpv/\(a)") } } label: { Lc(icon, size: 26).foregroundStyle(T.text) }.buttonStyle(.plain)
    }

    func track(_ t: J, queued: Bool) -> some View {
        var body: [String: Any] = ["videoId": t["videoId"].str ?? "", "name": t["name"].str ?? t["title"].str ?? "Titre inconnu",
                                   "artist": t["artist"].str ?? ""]
        body["thumbnail"] = t["thumbnail"].str.map { $0 as Any } ?? NSNull()
        return HStack {
            Row(icon: "music", title: body["name"] as? String ?? "", subtitle: t["artist"].str, tone: T.text2)
            Button { haptic(); store.run("Ajouté à la file") { try await API.shared.post("/api/mpv/queue/add", body); await loadQueue() } } label: {
                Lc("plus", size: 18).foregroundStyle(T.text2).frame(width: 36, height: 36)
            }.buttonStyle(.plain)
            Button { haptic(); store.run { try await API.shared.post("/api/mpv/queue/play-now", body); await loadQueue() } } label: {
                Lc("play", size: 18).foregroundStyle(T.accent).frame(width: 36, height: 36)
            }.buttonStyle(.plain)
        }
        .listRowBackground(T.surface)
    }

    func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        do {
            let j = try await API.shared.get("/ytm-api/search?q=\(q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q)")
            results = j.v is [Any] ? j.arr : (j["results"].exists ? j["results"].arr : j["songs"].arr)
        } catch { store.handle(error) }
        searching = false
    }

    func loadQueue() async {
        guard store.online else { return }
        if let j = try? await API.shared.get("/api/mpv/queue") { queue = j["queue"].arr }
    }
}
