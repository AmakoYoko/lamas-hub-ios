import SwiftUI

// Socle Lamas v2 en natif : fond système iOS (gris clair / noir) ou crème, cartes arrondies 18 pt
// à ombre douce, verre pour ce qui flotte, couleur propre à chaque appli.

enum Theme: String, CaseIterable, Identifiable {
    case systeme, clair, sombre
    var id: String { rawValue }
    var label: String { ["systeme": "Système", "clair": "Clair", "sombre": "Sombre"][rawValue]! }
    var scheme: ColorScheme? { self == .clair ? .light : self == .sombre ? .dark : nil }
}

enum S {
    static let creme = Color.dyn(0x000000, 0xf5efe4)
    static let cremeCard = Color.dyn(0x1c1c1e, 0xfffdf8)
    static var bg: Color { Shared.defaults.string(forKey: "hub.fond") == "creme" ? creme : Color(uiColor: .systemGroupedBackground) }
    static var card: Color { Shared.defaults.string(forKey: "hub.fond") == "creme" ? cremeCard : Color(uiColor: .secondarySystemGroupedBackground) }
    static let card2 = Color(uiColor: .tertiarySystemFill)
    static let text = Color.primary
    static let text2 = Color.secondary
    static let text3 = Color(uiColor: .tertiaryLabel)
    static let line = Color(uiColor: .separator).opacity(0.6)
    static let ok = Color(uiColor: .systemGreen)
    static let warn = Color(uiColor: .systemOrange)
    static let err = Color(uiColor: .systemRed)
    static let info = Color(uiColor: .systemBlue)
    static func grad(_ a: SubApp) -> LinearGradient {
        LinearGradient(colors: [Color(hex: a.tint), Color(hex: a.tint2)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct SocleCard: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(S.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }
}
extension View {
    func socleCard(_ padding: CGFloat = 16) -> some View { modifier(SocleCard(padding: padding)) }
    func socleBackground() -> some View { background(S.bg.ignoresSafeArea()) }
}

/// Icône d'appli façon PWA Lamas : dégradé de l'appli, pictogramme blanc.
struct AppGlyph: View {
    let app: SubApp
    var size: CGFloat = 56
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(S.grad(app))
            Lc(app.icon, size: size * 0.5).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

/// Icône Lucide avec repli si le nom est inconnu du catalogue.
struct Lci: View {
    let name: String?
    var fallback = "circle"
    var size: CGFloat = 18
    var body: some View {
        let n = name.flatMap { UIImage(named: $0) != nil ? $0 : nil } ?? fallback
        Lc(n, size: size)
    }
}
