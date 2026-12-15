import SwiftUI

/// Couleurs de l'interface web de Palabre (public/theme.css, style.css).
enum PT {
    static let accent = Color.dyn(0xe8906f, 0xc8623f)
    static let bg = Color.dyn(0x000000, 0xffffff)
    static let side = Color.dyn(0x1c1c1e, 0xf2f2f7)
    static let card2 = Color.dyn(0x2c2c2e, 0xf2f2f7)
}

struct PalabreModule: View {
    @StateObject var store = PalabreStore()
    var body: some View {
        SessionGate(app: .palabre, ready: store.loggedIn) { store.didLogin($0) } content: {
            TabView {
                ConvList(runningOnly: false)
                    .tabItem { Label { Text("Conversations") } icon: { Image("message-circle") } }
                ConvList(runningOnly: true)
                    .tabItem { Label { Text("En cours") } icon: { Image("activity") } }
                NavigationStack { PalabreMore() }
                    .tabItem { Label { Text("Plus") } icon: { Image("ellipsis") } }
            }
            .tint(PT.accent)
        }
        .environmentObject(store)
        .overlay(alignment: .bottom) { ToastView(text: store.toast) }
    }
}

struct ConvRoute: Hashable { let id: Int }

struct ConvList: View {
    @EnvironmentObject var store: PalabreStore
    let runningOnly: Bool
    @State private var search = ""
    @State private var path: [ConvRoute] = []
    @State private var showNew = false

    var filtered: [J] {
        let base = runningOnly ? store.convs.filter { $0["running"].bool ?? false } : store.convs
        return search.isEmpty ? base : base.filter { ($0["title"].str ?? "").localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack(path: $path) { list }
    }

    var list: some View {
        List {
            if !runningOnly && search.isEmpty {
                UsageCard(compact: true).listRowBackground(PT.bg).listRowSeparator(.hidden)
            }
            ForEach(filtered.indices, id: \.self) { i in
                let c = filtered[i]
                NavigationLink(value: ConvRoute(id: c["id"].int ?? 0)) { ConvRow(c: c) }
                    .listRowBackground(PT.bg)
                    .swipeActions {
                        Button(role: .destructive) { Task { await store.delete(c["id"].int ?? 0) } } label: { Label { Text("Supprimer") } icon: { Lc("trash-2") } }
                    }
            }
        }
        .listStyle(.plain)
        .background(PT.bg.ignoresSafeArea())
        .overlay {
            if store.convs.isEmpty && store.loading { ProgressView() }
            else if runningOnly && filtered.isEmpty { ContentUnavailableView { Label { Text("Rien en cours") } icon: { Lc("moon", size: 34) } } description: { Text("Les conversations où Claude travaille apparaissent ici.") } }
        }
        .searchable(text: $search, prompt: "Rechercher")
        .refreshable { await store.loadList() }
        .navigationTitle(runningOnly ? "En cours" : "Palabre")
        .navigationDestination(for: ConvRoute.self) { ConvView(model: ConvModel(id: $0.id, store: store)) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { new("auto") } label: { Label { Text("Rapide (automatique)") } icon: { Lc("sparkles") } }
                    Button { showNew = true } label: { Label { Text("Choisir machine, projet, modèle…") } icon: { Lc("sliders-horizontal") } }
                } label: { Lc("square-pen", size: 20) } primaryAction: { showNew = true }
            }
        }
        .sheet(isPresented: $showNew) {
            NewConvSheet { id in Task { await store.loadList(); path.append(ConvRoute(id: id)) } }.environmentObject(store)
        }
        .task {
            await store.loadList()
            while runningOnly && !Task.isCancelled { try? await Task.sleep(nanoseconds: 8_000_000_000); await store.loadList() }
        }
    }

    func new(_ mode: String) {
        haptic()
        Task { if let id = await store.create(mode: mode) { await store.loadList(); path.append(ConvRoute(id: id)) } }
    }
}

struct ConvRow: View {
    let c: J
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(PT.accent.opacity(0.15)).frame(width: 36, height: 36)
                Lc(c["mode"].str == "code" ? "terminal" : "message-circle", size: 16).foregroundStyle(PT.accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text((c["title"].str ?? "").isEmpty ? "Nouvelle conversation" : c["title"].str!).font(.body.weight(.medium)).lineLimit(1)
                HStack(spacing: 6) {
                    if c["running"].bool ?? false { Circle().fill(S.ok).frame(width: 7, height: 7) }
                    Text([c["host"].str, Fmt.ago(Fmt.epoch((c["updated_at"].dbl ?? 0) / 1000))].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(S.text2)
                }
            }
        }
    }
}

struct ConvView: View {
    @StateObject var model: ConvModel
    @State private var text = ""
    @State private var showSettings = false
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(model.messages) { m in MessageView(role: m.role, blocks: m.blocks, live: false, send: model.send) }
                    if model.running {
                        MessageView(role: "assistant", blocks: model.live, live: true, send: model.send)
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(model.status ?? "Claude réfléchit…").font(.caption).foregroundStyle(S.text2)
                        }
                    }
                    Color.clear.frame(height: 1).id("bas")
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PT.bg.ignoresSafeArea())
            .onChange(of: model.messages.count) { _, _ in withAnimation { proxy.scrollTo("bas") } }
            .onChange(of: model.live.map(\.text.count).reduce(0, +)) { _, _ in proxy.scrollTo("bas") }
        }
        .safeAreaInset(edge: .bottom) { composer }
        .navigationTitle(model.title.isEmpty ? "Conversation" : model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { VStack(spacing: 0) {
            Text(model.title.isEmpty ? "Conversation" : model.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(model.meta).font(.caption2).foregroundStyle(S.text2).lineLimit(1)
        } }
            ToolbarItem(placement: .topBarTrailing) { Button { showSettings = true } label: { Lc("sliders-horizontal", size: 19) } }
        }
        .sheet(isPresented: $showSettings) { ConvSettings(model: model).environmentObject(model.store) }
        .task { await model.load() }
        .onDisappear { model.close() }
    }

    var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Message", text: $text, axis: .vertical)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(PT.side, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            if model.running && text.isEmpty {
                Button { haptic(); model.stop() } label: {
                    Lc("square", size: 16).foregroundStyle(.white).frame(width: 40, height: 40).background(S.err, in: Circle())
                }
            } else {
                Button { model.send(text); text = "" } label: {
                    Lc("arrow-up", size: 18).foregroundStyle(.white).frame(width: 40, height: 40)
                        .background(text.isEmpty ? Color.gray.opacity(0.4) : PT.accent, in: Circle())
                }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }
}

struct MessageView: View {
    let role: String
    let blocks: [PBlock]
    let live: Bool
    let send: (String) -> Void

    var body: some View {
        if role == "user" {
            HStack {
                Spacer(minLength: 48)
                Text(blocks.map(\.text).joined(separator: "\n").replacingOccurrences(of: #"\[\[palabre:[a-z]+\]\][\s\S]*"#, with: "", options: .regularExpression))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(PT.accent, in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 6, topTrailingRadius: 18, style: .continuous))
                    .textSelection(.enabled)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(blocks) { b in
                    if b.type == "tool" { ToolRow(b: b) } else { MarkdownView(text: b.text, live: live, send: send) }
                }
            }
        }
    }
}

struct ToolRow: View {
    let b: PBlock
    @State private var open = false
    var summary: String {
        b.input["description"].str ?? b.input["command"].str ?? b.input["file_path"].str ?? b.input["pattern"].str ?? b.input["query"].str ?? b.input["prompt"].str ?? ""
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.snappy) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Lc(b.result == nil ? "loader" : b.isError ? "circle-alert" : "check", size: 13)
                        .foregroundStyle(b.isError ? S.err : S.text2)
                    Text(b.name).font(.caption.weight(.semibold))
                    Text(summary).font(.caption).foregroundStyle(S.text2).lineLimit(1)
                    Spacer(minLength: 0)
                    Lc(open ? "chevron-up" : "chevron-down", size: 12).foregroundStyle(S.text3)
                }
            }
            .buttonStyle(.plain)
            if open {
                Text(b.input["command"].str ?? summary).font(.caption.monospaced()).textSelection(.enabled)
                if let r = b.result {
                    Text(String(r.prefix(3000))).font(.caption2.monospaced()).foregroundStyle(S.text2).textSelection(.enabled)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(PT.card2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct PalabreMore: View {
    var body: some View {
        List {
            Section { UsageCard() }
            Section {
                Button { haptic(); HubState.shared.close() } label: {
                    HStack(spacing: 12) {
                        Lc("layout-grid", size: 18).foregroundStyle(S.text2).frame(width: 26)
                        VStack(alignment: .leading, spacing: 1) { Text("Lamas Hub").foregroundStyle(S.text); Text("Revenir aux applis").font(.caption).foregroundStyle(S.text2) }
                    }
                }
            }
            Section("Serveur") { Text(SubApp.palabre.server).foregroundStyle(S.text2) }
        }
        .navigationTitle("Plus")
    }
}
