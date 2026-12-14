import SwiftUI
import MapKit

/// Carte + GPS : position en direct (/api/car/nav-live), itinéraire en cours, envoi d'une destination à la voiture.
struct MapScreen: View {
    @EnvironmentObject var store: Store
    @State private var live = J(nil)
    @State private var route: [CLLocationCoordinate2D] = []
    @State private var routeId = ""
    @State private var places = J(nil)
    @State private var camera: MapCameraPosition = .automatic
    @State private var centered = false
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var picked: Place?
    @State private var showPlaces = false

    struct Place: Identifiable, Equatable {
        var id: String { "\(lat),\(lng)" }
        let name: String, addr: String, lat: Double, lng: Double
        var coord: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }
        var body: [String: Any] { ["name": name, "addr": addr, "lat": lat, "lng": lng] }
    }

    var carPos: (CLLocationCoordinate2D, Double?)? {
        if let lat = live["pos"]["lat"].dbl, let lon = live["pos"]["lon"].dbl { return (.init(latitude: lat, longitude: lon), live["pos"]["heading"].dbl) }
        if let lat = live["lastKnown"]["lat"].dbl, let lon = live["lastKnown"]["lon"].dbl { return (.init(latitude: lat, longitude: lon), live["lastKnown"]["heading"].dbl) }
        if let lat = live["parking"]["lat"].dbl, let lon = live["parking"]["lon"].dbl { return (.init(latitude: lat, longitude: lon), nil) }
        return nil
    }
    var navigating: Bool { (live["online"].bool ?? false) && live["mode"].str == "nav" && !(live["stale"].bool ?? false) }
    var dest: J { navigating ? live["stops"].arr.last ?? J(nil) : J(nil) }

    var body: some View {
        Map(position: $camera) {
            if let cp = carPos { Annotation("Edison", coordinate: cp.0) { CarPin(heading: live["pos"].exists ? cp.1 : nil) } }
            if navigating && !route.isEmpty { MapPolyline(coordinates: route).stroke(T.accent, lineWidth: 5) }
            if let lat = dest["lat"].dbl, let lng = dest["lng"].dbl {
                Marker(dest["name"].str ?? "Destination", image: "flag", coordinate: .init(latitude: lat, longitude: lng)).tint(T.danger)
            }
            if let p = picked { Marker(p.name, image: "map-pin", coordinate: p.coord).tint(T.info) }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls { MapCompass() }
        .overlay(alignment: .top) { searchBar }
        .overlay(alignment: .bottom) { bottomPanel }
        .overlay(alignment: .trailing) {
            Button { haptic(); recenter() } label: {
                Lc("locate-fixed", size: 20).foregroundStyle(T.text).frame(width: 46, height: 46)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(.trailing, 14)
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await loop() }
        .sheet(isPresented: $showPlaces) { placesSheet.presentationDetents([.medium, .large]) }
    }

    var searchBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Lc("search", size: 17).foregroundStyle(T.text3)
                TextField("Rechercher une destination", text: $query)
                    .submitLabel(.search).onSubmit { search() }.foregroundStyle(T.text)
                if !query.isEmpty { Button { query = ""; results = [] } label: { Lc("x", size: 16).foregroundStyle(T.text3) } }
                Button { haptic(); showPlaces = true } label: { Lc("star", size: 18).foregroundStyle(T.accent) }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            if !results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(results.prefix(6), id: \.self) { it in
                        Button { pick(it) } label: {
                            Row(icon: "map-pin", title: it.name ?? "Lieu", subtitle: it.placemark.title).padding(.vertical, 8).padding(.horizontal, 12)
                        }.buttonStyle(.plain)
                    }
                }
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .padding(.horizontal, 14).padding(.top, 6)
    }

    @ViewBuilder var bottomPanel: some View {
        if let p = picked {
            Card {
                Row(icon: "map-pin", title: p.name, subtitle: p.addr, tone: T.info)
                HStack(spacing: 10) {
                    Button("Annuler") { picked = nil }.buttonStyle(.bordered)
                    Button {
                        haptic(.medium)
                        let b = p.body
                        store.run("Destination envoyée à la voiture") {
                            try await API.shared.post("/api/car/destination", b)
                            picked = nil
                        }
                    } label: { Label { Text("Envoyer à la voiture") } icon: { Lc("navigation", size: 16) }.frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).foregroundStyle(Color(hex: 0x1c1300))
                }
            }
            .padding(14)
        } else if navigating {
            Card {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.date(Fmt.epoch(live["eta"].dbl), "HH:mm")).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("arrivée").font(.caption).foregroundStyle(T.text2)
                    }
                    Spacer()
                    Text(dest["name"].str ?? "").font(.subheadline).foregroundStyle(T.text2).lineLimit(2).multilineTextAlignment(.trailing)
                }
                Button(role: .destructive) {
                    haptic(.medium)
                    store.run("Navigation arrêtée") { try await API.shared.post("/api/car/nav-stop") }
                } label: { Text("Arrêter la navigation").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
            }
            .foregroundStyle(T.text)
            .padding(14)
        }
    }

    var placesSheet: some View {
        NavigationStack {
            List {
                if let h = place(places["home"]) { placeRow(h, icon: "house") }
                if let w = place(places["work"]) { placeRow(w, icon: "car") }
                let favs = places["favorites"].arr.compactMap(place)
                if !favs.isEmpty { Section("Favoris") { ForEach(favs) { placeRow($0, icon: "star") } } }
                let rec = places["recents"].arr.compactMap(place)
                if !rec.isEmpty { Section("Récents") { ForEach(rec) { placeRow($0, icon: "clock") } } }
            }
            .cliosList()
            .navigationTitle("Lieux").navigationBarTitleDisplayMode(.inline)
        }
        .task { places = (try? await API.shared.get("/api/car/nav-places")) ?? J(nil) }
    }

    func placeRow(_ p: Place, icon: String) -> some View {
        Button { picked = p; showPlaces = false; camera = .region(.init(center: p.coord, latitudinalMeters: 1500, longitudinalMeters: 1500)) } label: {
            Row(icon: icon, title: p.name, subtitle: p.addr)
        }.listRowBackground(T.surface)
    }

    func place(_ j: J) -> Place? {
        guard let lat = j["lat"].dbl, let lng = j["lng"].dbl else { return nil }
        return Place(name: j["name"].str ?? "Lieu", addr: j["addr"].str ?? "", lat: lat, lng: lng)
    }

    func pick(_ it: MKMapItem) {
        let c = it.placemark.coordinate
        picked = Place(name: it.name ?? "Lieu", addr: it.placemark.title ?? "", lat: c.latitude, lng: c.longitude)
        results = []; query = ""
        camera = .region(.init(center: c, latitudinalMeters: 1500, longitudinalMeters: 1500))
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    func search() {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = query
        if let cp = carPos { r.region = .init(center: cp.0, latitudinalMeters: 50_000, longitudinalMeters: 50_000) }
        MKLocalSearch(request: r).start { resp, _ in results = resp?.mapItems ?? [] }
    }

    func recenter() {
        if let cp = carPos { withAnimation { camera = .region(.init(center: cp.0, latitudinalMeters: 1200, longitudinalMeters: 1200)) } }
    }

    func loop() async {
        while !Task.isCancelled {
            do {
                let d = try await API.shared.get("/api/car/nav-live?routeId=\(routeId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")
                if d["coords"].exists && d["routeId"].str != routeId {
                    routeId = d["routeId"].str ?? ""
                    route = d["coords"].arr.compactMap { c in
                        guard let lng = c[0].dbl, let lat = c[1].dbl else { return nil }
                        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
                    }
                }
                live = d
                if !centered, carPos != nil { centered = true; recenter() }
            } catch { store.handle(error); if case APIError.unauthorized = error { return } }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }
}
