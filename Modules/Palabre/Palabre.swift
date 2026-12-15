import SwiftUI

// Module Palabre : conversations avec Claude (palabre.lamas.one, tdcufs1).
// Liste /api/conversations, fil /api/conversations/:id, envoi …/messages, direct …/events (SSE).

struct PBlock: Identifiable {
    let id = UUID()
    var type: String          // text | tool
    var text = ""
    var toolId = ""
    var name = ""
    var input = J(nil)
    var result: String?
    var isError = false

    init(_ j: J) {
        type = j["type"].str ?? "text"
        text = j["text"].str ?? ""
        toolId = j["id"].str ?? ""
        name = j["name"].str ?? ""
        input = j["input"]
        result = j["result"].str
        isError = j["is_error"].bool ?? false
    }
}

struct PMessage: Identifiable {
    let id: Int
    let role: String
    var blocks: [PBlock]
}

@MainActor
final class PalabreStore: ObservableObject {
    let api = API(app: .palabre)
    @Published var loggedIn = Hub.cookie(SubApp.palabre.id) != nil
    @Published var convs: [J] = []
    @Published var loading = false
    @Published var toast: String?

    func didLogin(_ c: String) { Hub.setCookie(SubApp.palabre.id, c); loggedIn = true; Task { await loadList() } }

    func loadList() async {
        loading = true
        defer { loading = false }
        do { convs = try await api.get("/api/conversations").arr } catch { handle(error) }
    }

    func create(mode: String) async -> Int? {
        do { return try await api.post("/api/conversations", ["mode": mode])["id"].int }
        catch { handle(error); return nil }
    }

    func delete(_ id: Int) async {
        do { try await api.call("/api/conversations/\(id)", method: "DELETE"); convs.removeAll { $0["id"].int == id } }
        catch { handle(error) }
    }

    func handle(_ e: Error) {
        if case APIError.unauthorized = e { Hub.setCookie(SubApp.palabre.id, nil); loggedIn = false; return }
        if (e as? URLError)?.code == .cancelled { return }
        flash(e.localizedDescription)
    }
    func flash(_ m: String) {
        toast = m
        Task { try? await Task.sleep(nanoseconds: 2_600_000_000); if toast == m { toast = nil } }
    }
}

/// Une conversation ouverte : historique + tour en cours en direct.
@MainActor
final class ConvModel: ObservableObject {
    let id: Int
    let store: PalabreStore
    @Published var title = ""
    @Published var conv = J(nil)
    @Published var meta = ""
    @Published var messages: [PMessage] = []
    @Published var live: [PBlock] = []        // réponse en cours
    @Published var running = false
    @Published var status: String?
    private var events: Task<Void, Never>?

    init(id: Int, store: PalabreStore) { self.id = id; self.store = store }

    func load() async {
        do {
            let r = try await store.api.get("/api/conversations/\(id)")
            let c = r["conv"]
            conv = c
            title = c["title"].str ?? ""
            meta = [c["mode"].str == "code" ? "Code" : "Chat", c["host"].str, c["model"].str].compactMap { $0 }.joined(separator: " · ")
            messages = r["messages"].arr.map { m in PMessage(id: m["id"].int ?? 0, role: m["role"].str ?? "user", blocks: m["blocks"].arr.map(PBlock.init)) }
            running = c["running"].bool ?? false
            if running { follow() } else { live = [] }
        } catch { store.handle(error) }
    }

    func send(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        haptic()
        var b = PBlock(J(["type": "text"])); b.text = t
        messages.append(PMessage(id: -Int.random(in: 1...999_999), role: "user", blocks: [b]))
        Task {
            do {
                try await store.api.post("/api/conversations/\(id)/messages", ["text": t])
                running = true
                follow()
            } catch { store.handle(error) }
        }
    }

    func stop() {
        Task { try? await store.api.post("/api/conversations/\(id)/stop") }
    }

    func follow() {
        events?.cancel()
        events = Task { [weak self] in await self?.runEvents() }
    }
    func close() { events?.cancel() }

    private func runEvents() async {
        do {
            let (bytes, _) = try await store.api.session.bytes(for: store.api.request("/api/conversations/\(id)/events", timeout: 600))
            for try await line in bytes.lines {
                guard line.hasPrefix("data:") else { continue }
                let e = J.parse(Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8))
                switch e["t"].str {
                case "snapshot":
                    live = e["blocks"].arr.map(PBlock.init)
                    status = e["status"].str
                    if !(e["running"].bool ?? false) { running = false; await load(); return }
                case "status": status = e["status"].str
                case "block":
                    let i = e["i"].int ?? live.count
                    let b = PBlock(e["block"])
                    if i < live.count { live[i] = b } else { live.append(b) }
                case "delta":
                    let i = e["i"].int ?? 0
                    if i < live.count { live[i].text += e["text"].str ?? "" } else { var b = PBlock(J(["type": "text"])); b.text = e["text"].str ?? ""; live.append(b) }
                case "tool_result":
                    if let k = live.firstIndex(where: { $0.toolId == e["id"].str }) {
                        live[k].result = e["result"].str; live[k].isError = e["is_error"].bool ?? false
                    }
                case "end":
                    running = false; status = nil
                    if let err = e["error"].str { store.flash(err) }
                    await load()
                    return
                default: break
                }
            }
        } catch {}
        if running { try? await Task.sleep(nanoseconds: 2_000_000_000); if !Task.isCancelled { await load() } }
    }
}
