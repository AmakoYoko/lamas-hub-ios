import SwiftUI
import MapKit

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var upkeep = J(nil)
    @State private var volume: Double = 0
    @State private var editingVolume = false

    var car: J { store.live["car"] }
    var system: J { store.live["system"] }
    var maintenance: Bool { system["maintenanceMode"].bool ?? store.lastKnown["settings"]["maintenanceMode"].bool ?? false }
    var loud: Bool { store.live["loud"].bool ?? store.lastKnown["loud"].bool ?? false }

    var body: some View {
        Screen {
            hero
            statsGrid
            if store.online { carState }
            actions
            parkingCard
            musicCard
            upkeepCard
        }
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await store.refreshStatic(); await loadUpkeep() }
        .task { await loadUpkeep() }
        .onChange(of: store.live["volume"]["level"].dbl) { _, v in if !editingVolume, let v { volume = v } }
    }

    var hero: some View {
        let fuel = store.fuel
        let pct = min(max((fuel ?? 0) / 100, 0), 1)
        let fuelTone = (fuel ?? 100) < 15 ? T.danger : T.accent
        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image("logo").resizable().scaledToFit().frame(width: 26, height: 26)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 7)).clipShape(RoundedRectangle(cornerRadius: 7))
                    Text("CliOS").font(.subheadline.weight(.semibold)).foregroundStyle(T.text2)
                    if !store.streamUp { ProgressView().controlSize(.mini) }
                }
                Text("Edison").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(T.text)
                HStack(spacing: 6) {
                    Pill(text: store.online ? "En ligne" : "Garée", tone: store.online ? T.ok : T.text3)
                    if store.online, let city = store.live["gps"]["city"].str { Pill(text: city, tone: T.text2, icon: "map-pin") }
                }
            }
            Spacer(minLength: 0)
            NavigationLink { FuelView() } label: {
                ZStack {
                    Circle().stroke(T.surface3, lineWidth: 9)
                    Circle().trim(from: 0, to: pct).stroke(fuelTone, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Lc("fuel", size: 14).foregroundStyle(fuelTone)
                        Text(Fmt.num(fuel)).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(T.text)
                        Text("%").font(.caption2).foregroundStyle(T.text3)
                    }
                }
                .frame(width: 96, height: 96)
            }.buttonStyle(.plain)
        }
        .padding(18)
        .background(
            LinearGradient(colors: [T.accent.opacity(0.16), T.surface], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(T.line, lineWidth: 1))
    }

    var statsGrid: some View {
        let env = store.env
        let v = env["voltage"].dbl
        let bat = env["battery"]
        let low = bat["lowVolt"].dbl ?? 11.1
        return HStack(spacing: 10) {
            Stat(label: bat["state"].str == "charging" ? "Charge" : "Batterie", value: Fmt.num(v, 1), unit: "V",
                 icon: "battery", tone: (v ?? 13) <= low ? T.danger : T.ok)
            Stat(label: "Intérieur", value: Fmt.num(env["temp"].dbl), unit: "°C", icon: "thermometer", tone: T.info)
            Stat(label: "Humidité", value: Fmt.num(env["hum"].dbl), unit: "%", icon: "droplets", tone: T.info)
        }
    }

    var carState: some View {
        let doors: [(String, String)] = [("p_avg", "Av. G"), ("p_avd", "Av. D"), ("p_arg", "Ar. G"), ("p_ard", "Ar. D"), ("coffre_o", "Coffre")]
        let open = doors.filter { car[$0.0].bool == true }.map(\.1)
        let lights: [(String, String)] = [("f_pos", "Position"), ("f_main", "Croisement"), ("f_route", "Route"),
                                          ("f_brou_av", "Brouillard av."), ("f_brou_ar", "Brouillard ar."), ("f_stop", "Stop"), ("f_recul", "Recul")]
        let on = lights.filter { car[$0.0].bool == true }.map(\.1)
        return Card {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vitesse").font(.caption).foregroundStyle(T.text2)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(Fmt.num(car["speed"].dbl)).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("km/h").font(.footnote).foregroundStyle(T.text3)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Rapport").font(.caption).foregroundStyle(T.text2)
                    Text(car["gear"].str ?? "—").font(.system(size: 34, weight: .bold, design: .rounded))
                }
            }
            Divider().overlay(T.line)
            HStack(spacing: 8) {
                Lc("door-open", size: 15).foregroundStyle(open.isEmpty ? T.ok : T.warn)
                Text(open.isEmpty ? "Tout est fermé" : "Ouvert : " + open.joined(separator: ", ")).font(.subheadline)
            }
            HStack(spacing: 8) {
                Lc("lightbulb", size: 15).foregroundStyle(on.isEmpty ? T.text3 : T.accent)
                Text(on.isEmpty ? "Feux éteints" : on.joined(separator: ", ")).font(.subheadline)
            }
        }
        .foregroundStyle(T.text)
    }

    var actions: some View {
        Card {
            HStack(alignment: .top) {
                QuickAction(label: "Maintenance", icon: maintenance ? "lock" : "lock-open", on: maintenance) {
                    store.run(maintenance ? "Maintenance désactivée" : "Maintenance activée") {
                        try await API.shared.post("/api/system/maintenance", ["enabled": !maintenance])
                    }
                }
                QuickAction(label: "LOUD", icon: "zap", on: loud) {
                    store.run { try await API.shared.post("/api/actions/loud-toggle") }
                }
                NavigationLink { ParkingView() } label: {
                    VStack(spacing: 8) {
                        ZStack { Circle().fill(T.surface2).frame(width: 52, height: 52); Lc("locate-fixed", size: 21).foregroundStyle(T.text) }
                        Text("Localiser").font(.caption.weight(.medium)).foregroundStyle(T.text2)
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(.plain)
                NavigationLink { RelaysView() } label: {
                    VStack(spacing: 8) {
                        ZStack { Circle().fill(T.surface2).frame(width: 52, height: 52); Lc("toggle-right", size: 21).foregroundStyle(T.text) }
                        Text("Relais").font(.caption.weight(.medium)).foregroundStyle(T.text2)
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(.plain)
            }
        }
    }

    var parkingCard: some View {
        let p = store.parking.exists ? store.parking : store.lastKnown["parking"]
        return Group {
            if let lat = p["lat"].dbl, let lon = p["lon"].dbl {
                NavigationLink { ParkingView() } label: {
                    Card(padding: 0) {
                        Map(initialPosition: .region(MKCoordinateRegion(center: .init(latitude: lat, longitude: lon),
                                                                         latitudinalMeters: 500, longitudinalMeters: 500)),
                            interactionModes: []) {
                            Annotation("", coordinate: .init(latitude: lat, longitude: lon)) { CarPin() }
                        }
                        .frame(height: 130)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18))
                        HStack {
                            Row(icon: "square-parking", title: store.online ? "En route" : "Garée à \(p["city"].str ?? "—")",
                                subtitle: Fmt.ago(Fmt.epoch(p["ts"].dbl)))
                            Lc("chevron-right", size: 15).foregroundStyle(T.text3)
                        }
                        .padding(.horizontal, 14).padding(.bottom, 12)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    var musicCard: some View {
        let mpv = store.live["mpv"]
        return Card {
            SectionTitle(text: "Musique", icon: "music")
            NavigationLink { MusicView() } label: {
                HStack(spacing: 12) {
                    AsyncImage(url: URL(string: mpv["thumbnail"].str ?? "")) { $0.resizable().scaledToFill() } placeholder: {
                        ZStack { T.surface2; Lc("music", size: 20).foregroundStyle(T.text3) }
                    }
                    .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mpv["title"].str ?? "Rien en lecture").foregroundStyle(T.text).lineLimit(1)
                        Text(mpv["artist"].str ?? (store.online ? "" : "Voiture hors ligne")).font(.caption).foregroundStyle(T.text3).lineLimit(1)
                    }
                    Spacer()
                }
            }.buttonStyle(.plain)
            HStack(spacing: 28) {
                Spacer()
                mpvButton("skip-back", "prev")
                Button { haptic(); store.run { try await API.shared.post("/api/mpv/pause") } } label: {
                    ZStack { Circle().fill(T.accent).frame(width: 52, height: 52)
                        Lc(mpv["isPaused"].bool == false ? "pause" : "play", size: 22).foregroundStyle(Color(hex: 0x1c1300)) }
                }.buttonStyle(.plain)
                mpvButton("skip-forward", "next")
                Spacer()
            }
            HStack(spacing: 10) {
                Button { haptic(); store.run { try await API.shared.post("/volume-api/mute") } } label: {
                    Lc(store.live["volume"]["muted"].bool == true ? "volume-x" : "volume-2", size: 18).foregroundStyle(T.text2)
                }.buttonStyle(.plain)
                Slider(value: $volume, in: 0...100) { e in
                    editingVolume = e
                    if !e { let v = Int(volume); store.run { try await API.shared.post("/volume-api/volume", ["level": v]) } }
                }
                Text("\(Int(volume))").font(.caption).monospacedDigit().foregroundStyle(T.text3).frame(width: 28)
            }
        }
        .disabled(!store.online)
        .opacity(store.online ? 1 : 0.55)
    }

    func mpvButton(_ icon: String, _ action: String) -> some View {
        Button { haptic(); store.run { try await API.shared.post("/api/mpv/\(action)") } } label: {
            Lc(icon, size: 22).foregroundStyle(T.text).frame(width: 44, height: 44)
        }.buttonStyle(.plain)
    }

    @ViewBuilder var upkeepCard: some View {
        let s = upkeep
        let overdue = s["overdue"].int ?? 0, soon = s["soon"].int ?? 0
        if s.exists {
            NavigationLink { MaintenanceView() } label: {
                Card {
                    HStack {
                        Row(icon: "wrench", title: "Entretien",
                            subtitle: overdue > 0 ? "\(overdue) en retard" : soon > 0 ? "\(soon) à prévoir bientôt" : "Rien d'urgent",
                            tone: overdue > 0 ? T.danger : soon > 0 ? T.warn : T.ok)
                        Lc("chevron-right", size: 15).foregroundStyle(T.text3)
                    }
                }
            }.buttonStyle(.plain)
        }
    }

    func loadUpkeep() async {
        if let j = try? await API.shared.get("/api/entretien/summary") {
            upkeep = j["summary"].exists ? j["summary"] : j
        }
        if let v = store.lastKnown["volume"]["level"].dbl { volume = v }
    }
}

struct CarPin: View {
    var heading: Double? = nil
    var body: some View {
        ZStack {
            Circle().fill(T.accent).frame(width: 34, height: 34).shadow(color: .black.opacity(0.35), radius: 4, y: 2)
            Lc(heading == nil ? "car" : "navigation", size: 17).foregroundStyle(Color(hex: 0x1c1300))
                .rotationEffect(.degrees((heading ?? 45) - 45))
        }
    }
}
