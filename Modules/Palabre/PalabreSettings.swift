import SwiftUI

// Nouvelle conversation (mode, machine, dossier, reprise de session, modèle, effort, permissions)
// et réglages d'une conversation (PATCH /api/conversations/:id). Listes issues de /api/state.

struct PState {
    var hosts: [J] = []
    var models: [J] = []
    var efforts: [String] = []
    var perms: [J] = []
    var defaults = J(nil)
    var loaded = false
}

extension PalabreStore {
    func loadState() async -> PState {
        do {
            let s = try await api.get("/api/state")
            return PState(hosts: s["hosts"].arr, models: s["models"].arr, efforts: s["efforts"].arr.compactMap(\.str),
                          perms: s["permissionModes"].arr, defaults: s["defaults"], loaded: true)
        } catch { handle(error); return PState() }
    }
}

let effortLabels = ["low": "Faible", "medium": "Moyen", "high": "Élevé", "xhigh": "Très élevé", "max": "Maximum"]

struct NewConvSheet: View {
    @EnvironmentObject var store: PalabreStore
    @Environment(\.dismiss) var dismiss
    let created: (Int) -> Void

    @State private var st = PState()
    @State private var mode = "auto"
    @State private var host = ""
    @State private var cwd = ""
    @State private var session: String?
    @State private var sessions: [J] = []
    @State private var model = ""
    @State private var effort = ""
    @State private var perm = "bypassPermissions"
    @State private var busy = false

    var hostHome: String { st.hosts.first { $0["name"].str == host }?["home"].str ?? "~" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: $mode) {
                        Text("Auto").tag("auto"); Text("Chat").tag("chat"); Text("Code").tag("code")
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(mode == "auto" ? "Machine et dossier choisis au premier message." : mode == "chat" ? "Discussion simple, recherche web." : "Claude Code dans un dossier de projet.")
                }
                if mode == "code" {
                    Section("Projet") {
                        Picker("Machine", selection: $host) {
                            ForEach(st.hosts.indices, id: \.self) { i in
                                Text(st.hosts[i]["label"].str ?? st.hosts[i]["name"].str ?? "").tag(st.hosts[i]["name"].str ?? "")
                            }
                        }
                        NavigationLink {
                            DirPicker(host: host, path: cwd.isEmpty ? hostHome : cwd) { cwd = $0; session = nil; Task { await loadSessions() } }
                        } label: {
                            HStack { Text("Dossier"); Spacer(); Text(cwd.isEmpty ? "~" : cwd.replacingOccurrences(of: hostHome, with: "~")).foregroundStyle(S.text2).lineLimit(1).truncationMode(.head) }
                        }
                    }
                    if !sessions.isEmpty {
                        Section("Reprendre une session") {
                            Picker("Session", selection: $session) {
                                Text("Nouvelle session").tag(String?.none)
                                ForEach(sessions.prefix(30).indices, id: \.self) { i in
                                    let s = sessions[i]
                                    Text("\(s["title"].str ?? "Session") · \(Fmt.ago(Fmt.epoch(s["mtime"].dbl.map { $0 > 1e12 ? $0 / 1000 : $0 })))").tag(s["id"].str)
                                }
                            }
                            .pickerStyle(.navigationLink)
                        }
                    }
                }
                Section("Session") {
                    Picker("Modèle", selection: $model) {
                        ForEach(st.models.indices, id: \.self) { i in Text(st.models[i]["label"].str ?? "").tag(st.models[i]["id"].str ?? "") }
                    }
                    Picker("Effort", selection: $effort) {
                        Text("Par défaut").tag("")
                        ForEach(st.efforts, id: \.self) { Text(effortLabels[$0] ?? $0).tag($0) }
                    }
                    if mode != "chat" {
                        Picker("Permissions", selection: $perm) {
                            ForEach(st.perms.indices, id: \.self) { i in Text(st.perms[i]["label"].str ?? "").tag(st.perms[i]["id"].str ?? "") }
                        }
                    }
                }
            }
            .navigationTitle("Nouvelle conversation").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { create() } label: { if busy { ProgressView() } else { Text("Créer").bold() } }.disabled(busy || !st.loaded)
                }
            }
            .task {
                st = await store.loadState()
                host = st.hosts.first?["name"].str ?? ""
                model = st.defaults["model"].str ?? st.models.first?["id"].str ?? ""
                effort = st.defaults["effort"].str ?? ""
            }
            .onChange(of: host) { _, _ in cwd = ""; session = nil; sessions = [] }
        }
        .tint(PT.accent)
    }

    func loadSessions() async {
        guard mode == "code", !cwd.isEmpty else { return }
        let q = "host=\(host.urlQ)&cwd=\(cwd.urlQ)"
        sessions = (try? await store.api.get("/api/sessions?\(q)").arr) ?? []
    }

    func create() {
        busy = true
        var b: [String: Any] = ["mode": mode, "model": model, "permission_mode": perm]
        if !effort.isEmpty { b["effort"] = effort }
        if mode == "code" { b["host"] = host; b["cwd"] = cwd.isEmpty ? hostHome : cwd; if let session { b["session_id"] = session } }
        Task {
            do {
                let r = try await store.api.post("/api/conversations", b)
                busy = false
                if let id = r["id"].int { dismiss(); created(id) }
            } catch { busy = false; store.handle(error) }
        }
    }
}

extension String {
    var urlQ: String { addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+"))) ?? self }
}

struct DirPicker: View {
    @EnvironmentObject var store: PalabreStore
    @Environment(\.dismiss) var dismiss
    let host: String
    @State var path: String
    let pick: (String) -> Void
    @State private var dirs: [String] = []
    @State private var loading = false

    var body: some View {
        List {
            Section {
                Button { pick(path); dismiss() } label: {
                    Label { Text("Choisir ce dossier").bold() } icon: { Lc("check") }
                }
            } footer: { Text(path).font(.caption.monospaced()) }
            Section {
                if path != "/" {
                    Button { open((path as NSString).deletingLastPathComponent) } label: { Label { Text("Dossier parent") } icon: { Lc("arrow-up") } }
                }
                ForEach(dirs, id: \.self) { d in
                    Button { open(d.hasPrefix("/") ? d : (path as NSString).appendingPathComponent(d)) } label: {
                        Label { Text((d as NSString).lastPathComponent).foregroundStyle(S.text) } icon: { Lc("folder").foregroundStyle(PT.accent) }
                    }
                }
            }
        }
        .overlay { if loading { ProgressView() } }
        .navigationTitle((path as NSString).lastPathComponent)
        .task { await load() }
    }

    func open(_ p: String) { path = p; Task { await load() } }
    func load() async {
        loading = true
        defer { loading = false }
        do {
            let r = try await store.api.get("/api/fs/dirs?host=\(host.urlQ)&path=\(path.urlQ)")
            if let p = r["path"].str { path = p }
            dirs = r["dirs"].arr.compactMap { $0.str ?? $0["name"].str }.filter { !$0.hasPrefix(".") || $0.count > 1 }
        } catch { store.handle(error) }
    }
}

struct ConvSettings: View {
    @EnvironmentObject var store: PalabreStore
    @Environment(\.dismiss) var dismiss
    @ObservedObject var model: ConvModel
    @State private var st = PState()
    @State private var title = ""
    @State private var llm = ""
    @State private var effort = ""
    @State private var perm = ""
    @State private var ask = "useful"
    @State private var card = "useful"
    @State private var resume = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Titre") { TextField("Titre", text: $title) }
                Section("Session") {
                    Picker("Modèle", selection: $llm) {
                        ForEach(st.models.indices, id: \.self) { i in Text(st.models[i]["label"].str ?? "").tag(st.models[i]["id"].str ?? "") }
                    }
                    Picker("Effort", selection: $effort) {
                        Text("Par défaut").tag("")
                        ForEach(st.efforts, id: \.self) { Text(effortLabels[$0] ?? $0).tag($0) }
                    }
                    Picker("Permissions", selection: $perm) {
                        ForEach(st.perms.indices, id: \.self) { i in Text(st.perms[i]["label"].str ?? "").tag(st.perms[i]["id"].str ?? "") }
                    }
                }
                Section("Interface") {
                    Picker("Questions à choix", selection: $ask) { Text("Si utile").tag("useful"); Text("Atelier").tag("workshop"); Text("Jamais").tag("off") }
                    Picker("Cartes", selection: $card) { Text("Si utile").tag("useful"); Text("Toujours").tag("always"); Text("Jamais").tag("off") }
                    Toggle("Reprise auto après la limite", isOn: $resume)
                }
                Section("Emplacement") {
                    LabeledContent("Machine", value: model.conv["host"].str ?? "")
                    LabeledContent("Dossier", value: model.conv["cwd"].str ?? "")
                    if let s = model.conv["session_id"].str { LabeledContent("Session", value: String(s.prefix(8))) }
                }
            }
            .navigationTitle("Réglages").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("OK") { save() }.bold() }
            }
            .task {
                st = await store.loadState()
                let c = model.conv
                title = c["title"].str ?? ""; llm = c["model"].str ?? ""; effort = c["effort"].str ?? ""
                perm = c["permission_mode"].str ?? "bypassPermissions"
                ask = c["ask_mode"].str ?? "useful"; card = c["card_mode"].str ?? "useful"; resume = (c["auto_resume"].int ?? 0) != 0
            }
        }
        .tint(PT.accent)
    }

    func save() {
        let b: [String: Any] = ["title": title, "model": llm, "effort": effort.isEmpty ? NSNull() : effort, "permission_mode": perm,
                                "ask_mode": ask, "card_mode": card, "auto_resume": resume]
        Task {
            do { try await store.api.call("/api/conversations/\(model.id)", method: "PATCH", body: b); dismiss(); await model.load() }
            catch { store.handle(error) }
        }
    }
}

// MARK: - Usage Claude (relevé de claude_api via /api/state)

struct UsageCard: View {
    @EnvironmentObject var store: PalabreStore
    var compact = false
    @State private var limits: [J] = []
    @State private var at: Date?
    static let labels = ["session": "Session (5 h)", "weekly_all": "Semaine", "weekly_opus": "Semaine Opus", "weekly_sonnet": "Semaine Sonnet"]

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            if !compact {
                HStack {
                    Lc("gauge", size: 16).foregroundStyle(PT.accent)
                    Text("Usage Claude").font(.headline)
                    Spacer()
                    if let at { Text("relevé \(Fmt.ago(at))").font(.caption2).foregroundStyle(S.text3) }
                }
            }
            if limits.isEmpty { Text("Usage indisponible").font(.caption).foregroundStyle(S.text2) }
            ForEach(limits.indices, id: \.self) { i in
                let l = limits[i]
                let p = l["percent"].dbl ?? 0
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(Self.labels[l["kind"].str ?? ""] ?? l["label"].str ?? "").font(.caption.weight(.medium))
                        if let r = l["resets_at"].str.flatMap(Self.iso) {
                            Text("· \(r.formatted(.dateTime.weekday(.abbreviated).hour().minute()))").font(.caption).foregroundStyle(S.text2)
                        }
                        Spacer()
                        Text("\(Int(p)) %").font(.caption.bold()).monospacedDigit()
                    }
                    ProgressView(value: min(p / 100, 1)).tint(p >= 100 ? S.err : p >= 75 ? S.warn : PT.accent)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                if let s = try? await store.api.get("/api/state") {
                    limits = s["usage"]["data"]["limits"].arr.filter { Self.labels[$0["kind"].str ?? ""] != nil }
                    at = s["usage"]["cached_at"].str.flatMap(Self.iso)
                }
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    static func iso(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
