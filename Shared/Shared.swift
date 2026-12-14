import Foundation
import SwiftUI

// Partagé entre l'appli et le widget : réglages (groupe d'applis), client HTTP, JSON souple, thème.

enum Shared {
    /// SideStore/AltStore renomme le groupe d'applis à l'installation (suffixe d'équipe) et l'écrit dans
    /// `ALTAppGroups` de l'Info.plist : on lit d'abord celui de l'appli ou de l'appli parente (pour le widget).
    static let group: String = {
        let base = "group.one.lamas.hub"
        func groups(_ info: [String: Any]?) -> [String] { info?["ALTAppGroups"] as? [String] ?? [] }
        let parent = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist")
        let all = groups(Bundle.main.infoDictionary) + groups(NSDictionary(contentsOf: parent) as? [String: Any])
        return all.first(where: { $0.hasPrefix(base) }) ?? base
    }()
    static let defaults = UserDefaults(suiteName: group) ?? .standard
    // Raccourcis historiques de CliOS (premier module du hub) : serveur et cookie de session de clios.
    static var server: String {
        get { SubApp.clios.server }
        set { SubApp.clios.server = newValue }
    }
    /// Valeur du cookie `session` de Flask (obtenu par la connexion SSO dans la feuille de connexion).
    static var sessionCookie: String? {
        get { Hub.cookie(SubApp.clios.id) }
        set { Hub.setCookie(SubApp.clios.id, newValue) }
    }
    static var host: String { URL(string: server)?.host ?? "" }
}

// MARK: - JSON souple (l'API clios renvoie des formes variées, souvent partielles)

struct J {
    let v: Any?
    init(_ v: Any?) { self.v = (v is NSNull) ? nil : v }
    static func parse(_ d: Data) -> J { J(try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed])) }

    subscript(_ k: String) -> J { J((v as? [String: Any])?[k]) }
    subscript(_ i: Int) -> J { let a = v as? [Any] ?? []; return J(i >= 0 && i < a.count ? a[i] : nil) }
    var arr: [J] { (v as? [Any] ?? []).map(J.init) }
    var obj: [String: J] { (v as? [String: Any] ?? [:]).mapValues(J.init) }
    var exists: Bool { v != nil }
    var dbl: Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }
    var int: Int? { dbl.map { Int($0) } }
    var str: String? {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }
    var bool: Bool? {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.intValue != 0 }
        if let s = v as? String { return ["1", "true", "on", "yes"].contains(s.lowercased()) }
        return nil
    }
}

// MARK: - Client HTTP

enum APIError: LocalizedError {
    case unauthorized, http(Int, String)
    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Session expirée, reconnecte-toi."
        case .http(_, let m): return m
        }
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    // Une redirection = la porte de connexion de Flask (302 vers /login) : on la traite comme 401.
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse,
                    newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

final class API {
    /// Client de CliOS ; chaque sous-appli a le sien (`API(app:)`), avec son serveur et son cookie.
    static let shared = API(app: .clios)
    let app: SubApp
    init(app: SubApp) { self.app = app }
    let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpShouldSetCookies = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
    }()

    func request(_ path: String, method: String = "GET", body: Any? = nil, timeout: TimeInterval = 15) -> URLRequest {
        var r = URLRequest(url: URL(string: app.server + path)!)
        r.httpMethod = method
        r.timeoutInterval = timeout
        if let c = Hub.cookie(app.id) { r.setValue("\(app.cookieName)=\(c)", forHTTPHeaderField: "Cookie") }
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    @discardableResult
    func call(_ path: String, method: String = "GET", body: Any? = nil, timeout: TimeInterval = 15) async throws -> J {
        let (data, resp) = try await session.data(for: request(path, method: method, body: body, timeout: timeout))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (300..<400).contains(code) || code == 401 { throw APIError.unauthorized }
        let j = J.parse(data)
        if code >= 400 { throw APIError.http(code, j["error"].str ?? "Erreur \(code)") }
        return j
    }
    func get(_ p: String) async throws -> J { try await call(p) }
    @discardableResult func post(_ p: String, _ body: Any? = [String: Any]()) async throws -> J { try await call(p, method: "POST", body: body) }
}

// MARK: - Thème CliOS (reprend static/ui.css : sombre par défaut, ambre)

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: alpha)
    }
    static func dyn(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .light ? UIColor(Color(hex: light)) : UIColor(Color(hex: dark)) })
    }
}

enum T {
    static let bg = Color.dyn(0x0a0a0b, 0xf2f2f7)
    static let surface = Color.dyn(0x141416, 0xffffff)
    static let surface2 = Color.dyn(0x1b1b1e, 0xf4f4f6)
    static let surface3 = Color.dyn(0x252529, 0xe6e6ea)
    static let text = Color.dyn(0xf4f4f5, 0x18181b)
    static let text2 = Color.dyn(0xa1a1aa, 0x52525b)
    static let text3 = Color.dyn(0x71717a, 0x71717a)
    static let accent = Color(hex: 0xffb84d)
    static let accent2 = Color(hex: 0xff8a5c)
    static let accentText = Color.dyn(0xffb84d, 0xa35400)
    static let ok = Color.dyn(0x32d74b, 0x1f7a35)
    static let warn = Color.dyn(0xffcc00, 0x9a5b00)
    static let danger = Color.dyn(0xff453a, 0xd70015)
    static let info = Color.dyn(0x0a84ff, 0x0062cc)
    static let line = Color.dyn(0xffffff, 0x000000).opacity(0.08)
    static let grad = LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Icône Lucide (PDF vectoriel en mode « template » dans le catalogue d'assets).
struct Lc: View {
    let name: String
    var size: CGFloat = 18
    init(_ name: String, size: CGFloat = 18) { self.name = name; self.size = size }
    var body: some View {
        Image(name).resizable().renderingMode(.template).scaledToFit().frame(width: size, height: size)
    }
}

enum Fmt {
    static func num(_ d: Double?, _ digits: Int = 0) -> String {
        guard let d else { return "—" }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "fr_FR"); f.numberStyle = .decimal
        f.minimumFractionDigits = digits; f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: d)) ?? "—"
    }
    static func ago(_ date: Date?) -> String {
        guard let date else { return "—" }
        let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "fr_FR"); f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: Date())
    }
    /// "2026-12-02 17:03:10" (heure locale du serveur)
    static func local(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Paris")
        for p in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            f.dateFormat = p; if let d = f.date(from: String(s.prefix(19))) { return d }
        }
        return nil
    }
    static func epoch(_ d: Double?) -> Date? {
        guard let d, d > 0 else { return nil }
        return Date(timeIntervalSince1970: d > 1e12 ? d / 1000 : d)
    }
    static func date(_ d: Date?, _ style: String = "d MMM HH:mm") -> String {
        guard let d else { return "—" }
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = style
        return f.string(from: d)
    }
}
