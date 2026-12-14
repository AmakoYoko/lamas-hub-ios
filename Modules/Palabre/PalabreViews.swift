import SwiftUI

struct PalabreModule: View {
    @StateObject var store = PalabreStore()
    var body: some View {
        SessionGate(app: .palabre, ready: store.loggedIn) { store.didLogin($0) } content: {
            ConvList()
        }
        .environmentObject(store)
        .overlay(alignment: .bottom) { ToastView(text: store.toast) }
    }
}

struct ConvRoute: Hashable { let id: Int }

struct ConvList: View {
    @EnvironmentObject var store: PalabreStore
    @State private var search = ""
    @State private var path: [ConvRoute] = []

    var filtered: [J] {
        search.isEmpty ? store.convs : store.convs.filter { ($0["title"].str ?? "").localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack(path: $path) { list }
    }

    var list: some View {
        List {
            ForEach(filtered.indices, id: \.self) { i in
                let c = filtered[i]
                NavigationLink(value: ConvRoute(id: c["id"].int ?? 0)) { ConvRow(c: c) }
                    .listRowBackground(S.card)
                    .swipeActions {
                        Button(role: .destructive) { Task { await store.delete(c["id"].int ?? 0) } } label: { Label { Text("Supprimer") } icon: { Lc("trash-2") } }
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .socleBackground()
        .overlay { if store.convs.isEmpty && store.loading { ProgressView() } }
        .searchable(text: $search, prompt: "Rechercher")
        .refreshable { await store.loadList() }
        .navigationTitle("Palabre")
        .navigationDestination(for: ConvRoute.self) { ConvView(model: ConvModel(id: $0.id, store: store)) }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { HubBackButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { new("auto") } label: { Label { Text("Automatique") } icon: { Lc("sparkles") } }
                    Button { new("chat") } label: { Label { Text("Chat") } icon: { Lc("message-circle") } }
                    Button { new("code") } label: { Label { Text("Code") } icon: { Lc("terminal") } }
                } label: { Lc("square-pen", size: 20) } primaryAction: { new("auto") }
            }
        }
        .task { await store.loadList() }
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
                Circle().fill(Color.accentColor.opacity(0.15)).frame(width: 36, height: 36)
                Lc(c["mode"].str == "code" ? "terminal" : "message-circle", size: 16).foregroundStyle(Color.accentColor)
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
            .socleBackground()
            .onChange(of: model.messages.count) { _, _ in withAnimation { proxy.scrollTo("bas") } }
            .onChange(of: model.live.map(\.text.count).reduce(0, +)) { _, _ in proxy.scrollTo("bas") }
        }
        .safeAreaInset(edge: .bottom) { composer }
        .navigationTitle(model.title.isEmpty ? "Conversation" : model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { VStack(spacing: 0) {
            Text(model.title.isEmpty ? "Conversation" : model.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(model.meta).font(.caption2).foregroundStyle(S.text2).lineLimit(1)
        } } }
        .task { await model.load() }
        .onDisappear { model.close() }
    }

    var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Message", text: $text, axis: .vertical)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(S.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            if model.running && text.isEmpty {
                Button { haptic(); model.stop() } label: {
                    Lc("square", size: 16).foregroundStyle(.white).frame(width: 40, height: 40).background(S.err, in: Circle())
                }
            } else {
                Button { model.send(text); text = "" } label: {
                    Lc("arrow-up", size: 18).foregroundStyle(.white).frame(width: 40, height: 40)
                        .background(text.isEmpty ? Color.gray.opacity(0.4) : Color.accentColor, in: Circle())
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
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
        .background(S.card2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
