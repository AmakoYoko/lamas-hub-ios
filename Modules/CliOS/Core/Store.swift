import Foundation
import SwiftUI
import WidgetKit

/// État global : connexion + flux temps réel /api/stream (SSE, ~1/s quand la voiture répond).
@MainActor
final class Store: ObservableObject {
    @Published var loggedIn = Shared.sessionCookie != nil
    @Published var live = J(nil)            // charge utile du flux : online, car, gps, system, mpv, env, loud, volume, fuel
    @Published var lastKnown = J(nil)       // /api/last-known (persisté côté serveur)
    @Published var parking = J(nil)
    @Published var streamUp = false
    @Published var toast: String?

    private var streamTask: Task<Void, Never>?

    var online: Bool { live["online"].bool ?? false }
    var env: J { live["env"].exists ? live["env"] : lastKnown["env"] }
    var fuel: Double? { live["fuel"].dbl ?? lastKnown["fuel"].dbl }

    func start() {
        guard loggedIn else { return }
        Task { await refreshStatic() }
        startStream()
    }

    func stop() { streamTask?.cancel(); streamTask = nil; streamUp = false }

    func refreshStatic() async {
        do {
            async let lk = API.shared.get("/api/last-known")
            async let pk = API.shared.get("/api/parking")
            lastKnown = try await lk
            parking = try await pk
            WidgetCenter.shared.reloadAllTimelines()
        } catch { handle(error) }
    }

    private func startStream() {
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let req = API.shared.request("/api/stream", timeout: 60)
                    let (bytes, resp) = try await API.shared.session.bytes(for: req)
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    if code != 200 { throw code >= 300 && code < 400 || code == 401 ? APIError.unauthorized : APIError.http(code, "Flux \(code)") }
                    await MainActor.run { self?.streamUp = true }
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = J.parse(Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8))
                        await MainActor.run { self?.live = payload }
                    }
                } catch {
                    if case APIError.unauthorized = error { await MainActor.run { self?.logout() }; return }
                }
                await MainActor.run { self?.streamUp = false }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    func handle(_ error: Error) {
        if case APIError.unauthorized = error { logout(); return }
        if (error as? URLError)?.code == .cancelled { return }
        flash(error.localizedDescription)
    }

    func flash(_ msg: String) {
        toast = msg
        Task { try? await Task.sleep(nanoseconds: 2_600_000_000); if toast == msg { toast = nil } }
    }

    /// Exécute une commande et affiche l'erreur éventuelle.
    func run(_ ok: String? = nil, _ op: @escaping () async throws -> Void) {
        Task {
            do { try await op(); if let ok { flash(ok) } }
            catch { handle(error) }
        }
    }

    func didLogin(cookie: String) {
        Shared.sessionCookie = cookie
        loggedIn = true
        start()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func logout() {
        stop()
        Shared.sessionCookie = nil
        loggedIn = false
        live = J(nil)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

