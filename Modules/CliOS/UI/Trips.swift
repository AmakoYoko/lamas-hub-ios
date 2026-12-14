import SwiftUI
import MapKit
import Charts

struct TripsView: View {
    @EnvironmentObject var store: Store
    @State private var trips: [J] = []
    @State private var loading = true

    var grouped: [(String, [J])] {
        var out: [(String, [J])] = []
        for t in trips {
            let day = Fmt.date(Fmt.local(t["start_time"].str), "EEEE d MMMM")
            if out.last?.0 == day { out[out.count - 1].1.append(t) } else { out.append((day, [t])) }
        }
        return out
    }

    var body: some View {
        List {
            if !trips.isEmpty { Section { summary } }
            ForEach(Array(grouped.enumerated()), id: \.offset) { _, g in
                let items = g.1
                Section(g.0.capitalized) {
                    ForEach(items.indices, id: \.self) { i in
                        let t = items[i]
                        NavigationLink { TripDetail(trip: t) } label: {
                            Row(icon: "route",
                                title: "\(t["start_city"].str ?? "?") → \(t["end_city"].str ?? "?")",
                                subtitle: "\(Fmt.date(Fmt.local(t["start_time"].str), "HH:mm")) · \(Fmt.num(t["duration_min"].dbl)) min · moy. \(Fmt.num(t["v_avg"].dbl)) km/h",
                                trailing: "\(Fmt.num(t["distance_km"].dbl, 1)) km")
                        }
                        .listRowBackground(T.surface)
                    }
                }
            }
            if trips.isEmpty && !loading { Empty(icon: "route", text: "Aucun trajet enregistré").listRowBackground(Color.clear) }
        }
        .cliosList()
        .overlay { if loading && trips.isEmpty { ProgressView() } }
        .navigationTitle("Trajets")
        .refreshable { await load() }
        .task { if trips.isEmpty { await load() } }
    }

    var summary: some View {
        let week = trips.filter { (Fmt.local($0["start_time"].str) ?? .distantPast) > Date().addingTimeInterval(-7 * 86400) }
        let km = week.compactMap { $0["distance_km"].dbl }.reduce(0, +)
        let min = week.compactMap { $0["duration_min"].dbl }.reduce(0, +)
        return HStack(spacing: 10) {
            Stat(label: "7 jours", value: Fmt.num(km), unit: "km", icon: "route")
            Stat(label: "Au volant", value: Fmt.num(min / 60, 1), unit: "h", icon: "clock", tone: T.info)
        }
        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    }

    func load() async {
        loading = true
        do {
            let j = try await API.shared.get("/api/trips")
            trips = j.arr.sorted { ($0["start_time"].str ?? "") > ($1["start_time"].str ?? "") }
        } catch { store.handle(error) }
        loading = false
    }
}

struct TripDetail: View {
    let trip: J
    @EnvironmentObject var store: Store
    @State private var points: [J] = []

    var coords: [CLLocationCoordinate2D] {
        points.compactMap { p in
            guard let la = p["lat"].dbl, let lo = p["lon"].dbl, la != 0 else { return nil }
            return .init(latitude: la, longitude: lo)
        }
    }

    var body: some View {
        Screen {
            Card(padding: 0) {
                Map {
                    if coords.count > 1 { MapPolyline(coordinates: coords).stroke(T.accent, lineWidth: 4) }
                    if let a = coords.first { Marker("Départ", coordinate: a).tint(T.ok) }
                    if let b = coords.last, coords.count > 1 { Marker("Arrivée", coordinate: b).tint(T.danger) }
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                Stat(label: "Distance", value: Fmt.num(trip["distance_km"].dbl, 1), unit: "km", icon: "route")
                Stat(label: "Durée", value: Fmt.num(trip["duration_min"].dbl), unit: "min", icon: "clock", tone: T.info)
                Stat(label: "Vitesse moy.", value: Fmt.num(trip["v_avg"].dbl), unit: "km/h", icon: "gauge")
                Stat(label: "Vitesse max", value: Fmt.num(trip["v_max"].dbl), unit: "km/h", icon: "gauge", tone: T.warn)
                Stat(label: "Régime moy.", value: Fmt.num(trip["rpm_avg"].dbl), unit: "tr/min", icon: "activity", tone: T.info)
                Stat(label: "Essence", value: Fmt.num(trip["fuel_start"].dbl), unit: "→ \(Fmt.num(trip["fuel_end"].dbl)) %", icon: "fuel")
            }
            if points.count > 2 {
                Card {
                    SectionTitle(text: "Vitesse", icon: "gauge")
                    Chart(points.indices, id: \.self) { i in
                        LineMark(x: .value("t", i), y: .value("km/h", points[i]["speed"].dbl ?? 0))
                            .foregroundStyle(T.accent).interpolationMethod(.monotone)
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 140)
                }
            }
        }
        .navigationTitle("\(trip["start_city"].str ?? "") → \(trip["end_city"].str ?? "")")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let id = trip["id"].int else { return }
            do { points = try await API.shared.get("/api/trips/\(id)/points").arr } catch { store.handle(error) }
        }
    }
}
