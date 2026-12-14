import SwiftUI

/// Point d'entrée du module CliOS dans Lamas Hub : la session clios est obtenue en silence
/// grâce à la connexion SSO globale du hub (SessionGate).
struct CliosModule: View {
    @StateObject var store = Store()
    @Environment(\.scenePhase) var phase

    var body: some View {
        SessionGate(app: .clios, ready: store.loggedIn) { store.didLogin(cookie: $0) } content: { RootView() }
            .environmentObject(store)
            .tint(T.accent)
            .onAppear { store.start() }
            .onDisappear { store.stop() }
            .onChange(of: phase) { _, p in
                if p == .active { store.start() } else if p == .background { store.stop() }
            }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { HomeView() }
                .tabItem { Label { Text("Accueil") } icon: { Image("house") } }.tag(0)
            NavigationStack { MapScreen() }
                .tabItem { Label { Text("Carte") } icon: { Image("map") } }.tag(1)
            NavigationStack { TripsView() }
                .tabItem { Label { Text("Trajets") } icon: { Image("route") } }.tag(2)
            NavigationStack { MoreView() }
                .tabItem { Label { Text("Plus") } icon: { Image("ellipsis") } }.tag(3)
        }
        .overlay(alignment: .top) {
            if let t = store.toast {
                Text(t).font(.subheadline.weight(.medium)).foregroundStyle(T.text)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 6).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: store.toast)
    }
}

// MARK: - Briques visuelles (cartes .card / .well de ui.css)

struct Card<C: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder let content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(T.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(T.line, lineWidth: 1))
    }
}

struct SectionTitle: View {
    let text: String
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 8) {
            if let icon { Lc(icon, size: 15).foregroundStyle(T.accent) }
            Text(text.uppercased()).font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(T.text3)
        }
    }
}

struct Stat: View {
    let label: String
    let value: String
    var unit: String = ""
    var icon: String
    var tone: Color = T.accent
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Lc(icon, size: 14).foregroundStyle(tone)
                Text(label).font(.caption).foregroundStyle(T.text2).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(T.text).lineLimit(1).minimumScaleFactor(0.7)
                if !unit.isEmpty { Text(unit).font(.footnote.weight(.medium)).foregroundStyle(T.text3) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(T.surface2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct Pill: View {
    let text: String
    var tone: Color = T.text2
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 5) {
            if let icon { Lc(icon, size: 12) } else { Circle().frame(width: 7, height: 7) }
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundStyle(tone)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(tone.opacity(0.14), in: Capsule())
    }
}

struct QuickAction: View {
    let label: String
    let icon: String
    var on = false
    let action: () -> Void
    var body: some View {
        Button { haptic(); action() } label: {
            VStack(spacing: 8) {
                ZStack {
                    Circle().fill(on ? AnyShapeStyle(T.accent) : AnyShapeStyle(T.surface2)).frame(width: 52, height: 52)
                    Lc(icon, size: 21).foregroundStyle(on ? Color(hex: 0x1c1300) : T.text)
                }
                Text(label).font(.caption.weight(.medium)).foregroundStyle(T.text2).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

struct Row: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var trailing: String? = nil
    var tone: Color = T.accent
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tone.opacity(0.16)).frame(width: 34, height: 34)
                Lc(icon, size: 17).foregroundStyle(tone)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(T.text)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(T.text3).lineLimit(2) }
            }
            Spacer(minLength: 6)
            if let trailing { Text(trailing).font(.subheadline).monospacedDigit().foregroundStyle(T.text2) }
        }
        .contentShape(Rectangle())
    }
}

struct Screen<C: View>: View {
    @ViewBuilder let content: C
    var body: some View {
        ScrollView { VStack(spacing: 14) { content }.padding(.horizontal, 16).padding(.vertical, 12) }
            .background(T.bg.ignoresSafeArea())
            .scrollContentBackground(.hidden)
            .toolbarBackground(T.bg, for: .navigationBar)
    }
}

struct Empty: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            Lc(icon, size: 30).foregroundStyle(T.text3)
            Text(text).font(.subheadline).foregroundStyle(T.text2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40)
    }
}

extension View {
    func cliosList() -> some View {
        self.scrollContentBackground(.hidden).background(T.bg.ignoresSafeArea())
            .listRowBackground(T.surface)
            .listSectionSpacing(.compact)
            .toolbarBackground(T.bg, for: .navigationBar)
    }
}
