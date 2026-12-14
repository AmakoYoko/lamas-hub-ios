import SwiftUI

// Module Logis : domotique (logis.lamas.one). /api/bootstrap pour le registre, /api/stream (SSE)
// pour les états en direct, /api/command pour agir.

struct LEntity: Identifiable {
    let id: String
    let domain: String
    let name: String
    let icon: String?
    let room: String?
    let unit: String?
    let cls: String?
    let caps: J
    let confirmOff: Bool
    let ambient: Bool
}

struct LState { let state: String; let attrs: J }

@MainActor
final class LogisStore: ObservableObject {
    let api = API(app: .logis)
    @Published var loggedIn = Hub.cookie(SubApp.logis.id) != nil
    @Published var loaded = false
    @Published var floors: [J] = []
    @Published var rooms: [J] = []
    @Published var entities: [String: LEntity] = [:]
    @Published var states: [String: LState] = [:]
    @Published var scenes: [J] = []
    @Published var name: String?
    @Published var toast: String?
    @Published var live = false
    private var stream: Task<Void, Never>?

    func didLogin(_ c: String) { Hub.setCookie(SubApp.logis.id, c); loggedIn = true; start() }

    func start() {
        guard loggedIn else { return }
        Task { await load() }
        stream?.cancel()
        stream = Task { [weak self] in await self?.runStream() }
    }
    func stop() { stream?.cancel(); stream = nil; live = false }

    func load() async {
        do {
            let b = try await api.get("/api/bootstrap")
            name = b["viewer"]["name"].str
            floors = b["floors"].arr
            rooms = b["rooms"].arr.sorted { ($0["order"].dbl ?? 0) < ($1["order"].dbl ?? 0) }
            scenes = b["scenes"].arr
            var ents: [String: LEntity] = [:]
            for e in b["entities"].arr {
                guard let id = e["id"].str, e["category"].str == nil, !(e["hidden"].bool ?? false), !(e["disabled"].bool ?? false) else { continue }
                ents[id] = LEntity(id: id, domain: e["domain_override"].str ?? e["domain"].str ?? "", name: e["display"].str ?? e["name"].str ?? id,
                                   icon: e["icon"].str, room: e["room"].str ?? e["room_id"].str, unit: e["unit"].str, cls: e["class"].str,
                                   caps: e["caps"], confirmOff: e["confirm_off"].bool ?? false, ambient: e["ambient"].bool ?? false)
            }
            entities = ents
            for s in b["states"].arr { apply(s) }
            loaded = true
        } catch { handle(error) }
    }

    private func apply(_ s: J) {
        guard let id = s["entity_id"].str else { return }
        states[id] = LState(state: s["state"].str ?? "", attrs: s["attrs"])
    }

    private func runStream() async {
        while !Task.isCancelled {
            do {
                let (bytes, resp) = try await api.session.bytes(for: api.request("/api/stream", timeout: 60))
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code != 200 { throw (300..<400).contains(code) || code == 401 ? APIError.unauthorized : APIError.http(code, "Flux \(code)") }
                live = true
                var event = ""
                for try await line in bytes.lines {
                    if line.hasPrefix("event:") { event = line.dropFirst(6).trimmingCharacters(in: .whitespaces); continue }
                    guard line.hasPrefix("data:") else { continue }
                    let d = J.parse(Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8))
                    switch event {
                    case "s": d.arr.forEach(apply)
                    case "r": await load()
                    default: break
                    }
                }
            } catch {
                if case APIError.unauthorized = error { handle(error); return }
            }
            live = false
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    func handle(_ e: Error) {
        if case APIError.unauthorized = e { stop(); Hub.setCookie(SubApp.logis.id, nil); loggedIn = false; return }
        if (e as? URLError)?.code == .cancelled { return }
        flash(e.localizedDescription)
    }
    func flash(_ m: String) {
        toast = m
        Task { try? await Task.sleep(nanoseconds: 2_600_000_000); if toast == m { toast = nil } }
    }

    func cmd(_ id: String, _ action: String, _ params: [String: Any] = [:]) {
        haptic()
        Task {
            do { try await api.post("/api/command", ["entity_id": id, "action": action, "params": params]) }
            catch { handle(error) }
        }
    }
    func activate(_ scene: J) {
        guard let id = scene["id"].str else { return }
        haptic(.medium)
        Task {
            do { try await api.post("/api/scenes/\(id)/activate"); flash("\(scene["name"].str ?? "Scène") activée") }
            catch { handle(error) }
        }
    }

    // MARK: lecture

    func entities(in room: String?) -> [LEntity] {
        entities.values.filter { $0.room == room && Self.shown.contains($0.domain) }
            .sorted { (Self.rank[$0.domain] ?? 9, $0.name) < (Self.rank[$1.domain] ?? 9, $1.name) }
    }
    static let shown: Set<String> = ["light", "switch", "fan", "cover", "climate", "lock", "media", "button", "sensor", "binary_sensor", "vacuum", "valve", "humidifier", "siren", "water_heater"]
    static let rank: [String: Int] = ["light": 0, "switch": 1, "fan": 1, "cover": 2, "climate": 3, "lock": 4, "media": 5, "vacuum": 6, "button": 7, "binary_sensor": 8, "sensor": 9]

    var lightsOn: Int { entities.values.filter { $0.domain == "light" && !$0.ambient && states[$0.id]?.state == "on" }.count }
    func lightsOn(room: String) -> Int { entities.values.filter { $0.room == room && $0.domain == "light" && states[$0.id]?.state == "on" }.count }
    func temperature(room: String) -> Double? {
        entities.values.first { $0.room == room && $0.domain == "sensor" && $0.cls == "temperature" }.flatMap { states[$0.id]?.state }.flatMap(Double.init)
    }
}

// MARK: - Logique des tuiles (reprend tap() de public/js/tiles.js)

@MainActor
enum LogisUI {
    static let toggles: Set<String> = ["light", "switch", "fan", "humidifier", "siren", "valve", "water_heater"]
    static func isOn(_ e: LEntity, _ s: LState?) -> Bool {
        guard let st = s?.state else { return false }
        return ["on", "open", "opening", "playing", "unlocked", "cleaning", "heat", "cool", "auto", "heat_cool"].contains(st)
    }
    static func unavailable(_ s: LState?) -> Bool { s == nil || s?.state == "unavailable" || s?.state == "unknown" }

    static func icon(_ e: LEntity) -> String {
        switch e.domain {
        case "light": return "lightbulb"
        case "switch": return "power"
        case "fan": return "fan"
        case "cover": return "blinds"
        case "climate": return "thermometer"
        case "lock": return "lock"
        case "media": return "tv"
        case "button": return "circle-dot"
        case "vacuum": return "bot"
        case "binary_sensor": return e.cls == "door" || e.cls == "window" ? "door-open" : e.cls == "motion" ? "activity" : "circle-dot"
        case "sensor":
            switch e.cls {
            case "temperature": return "thermometer"
            case "humidity": return "droplets"
            case "power", "energy": return "zap"
            case "battery": return "battery"
            default: return "gauge"
            }
        default: return "circle"
        }
    }

    static func stateText(_ e: LEntity, _ s: LState?) -> String {
        guard let s, !unavailable(s) else { return "Indisponible" }
        switch e.domain {
        case "sensor":
            let n = Double(s.state).map { Fmt.num($0, abs($0) < 100 && $0 != $0.rounded() ? 1 : 0) } ?? s.state
            return e.unit.map { "\(n) \($0)" } ?? n
        case "light":
            if s.state == "on", let b = s.attrs["brightness"].dbl { return "\(Int(b)) %" }
            return s.state == "on" ? "Allumée" : "Éteinte"
        case "cover":
            if let p = s.attrs["position"].dbl, s.state != "closed" { return "Ouvert \(Int(p)) %" }
            return ["open": "Ouvert", "closed": "Fermé", "opening": "Ouverture…", "closing": "Fermeture…"][s.state] ?? s.state
        case "climate":
            let cur = s.attrs["current"].dbl ?? s.attrs["current_temperature"].dbl
            let tgt = s.attrs["temperature"].dbl ?? s.attrs["target"].dbl
            return [cur.map { "\(Fmt.num($0, 1))°" }, tgt.map { "→ \(Fmt.num($0, 1))°" }].compactMap { $0 }.joined(separator: " ")
        case "lock": return s.state == "locked" ? "Verrouillé" : s.state == "unlocked" ? "Déverrouillé" : s.state
        case "binary_sensor":
            let on = s.state == "on"
            switch e.cls {
            case "door", "window", "opening": return on ? "Ouvert" : "Fermé"
            case "motion", "occupancy", "presence": return on ? "Détecté" : "Rien"
            default: return on ? "Actif" : "Inactif"
            }
        case "media": return ["playing": "Lecture", "paused": "Pause", "off": "Éteint", "idle": "Veille"][s.state] ?? s.state
        case "button": return "Appuyer"
        default: return ["on": "Allumé", "off": "Éteint"][s.state] ?? s.state
        }
    }

    /// Action au toucher ; nil = ouvrir la fiche.
    static func tap(_ e: LEntity, _ s: LState?, _ store: LogisStore) -> Bool {
        guard !unavailable(s) else { return false }
        if toggles.contains(e.domain) {
            if e.confirmOff && isOn(e, s) { return false }
            store.cmd(e.id, "toggle"); return true
        }
        switch e.domain {
        case "button": store.cmd(e.id, "press"); store.flash("\(e.name) : envoyé"); return true
        case "cover":
            let moving = s?.state == "opening" || s?.state == "closing"
            store.cmd(e.id, moving ? "stop" : s?.state == "open" ? "close" : "open"); return true
        case "media": store.cmd(e.id, s?.state == "off" ? "turn_on" : s?.state == "playing" ? "pause" : "play"); return true
        case "vacuum": store.cmd(e.id, ["cleaning", "returning"].contains(s?.state ?? "") ? "pause" : "start"); return true
        default: return false
        }
    }
}
