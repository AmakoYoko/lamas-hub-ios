import WidgetKit
import SwiftUI
import AppIntents

@main
struct HubWidgets: WidgetBundle {
    var body: some Widget {
        LauncherWidget()
        CliosWidget()
        LamasWidget()
        LamasLiveActivity()
        OpenAppControl()
    }
}

// MARK: - Lanceur : une appli (petit) ou toutes (moyen)

struct LauncherConfig: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Lanceur Lamas"
    @Parameter(title: "Appli", default: .clios) var app: SubAppEnum
}

struct LauncherEntry: TimelineEntry { let date: Date; let app: SubApp }

struct LauncherProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LauncherEntry { LauncherEntry(date: .now, app: .clios) }
    func snapshot(for c: LauncherConfig, in context: Context) async -> LauncherEntry { LauncherEntry(date: .now, app: c.app.app) }
    func timeline(for c: LauncherConfig, in context: Context) async -> Timeline<LauncherEntry> {
        Timeline(entries: [LauncherEntry(date: .now, app: c.app.app)], policy: .never)
    }
}

struct LauncherView: View {
    let e: LauncherEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            if family == .systemSmall {
                tile(e.app, big: true).widgetURL(e.app.url)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Lc("layout-grid", size: 13).foregroundStyle(T.accent)
                        Text("Lamas").font(.caption.weight(.semibold)).foregroundStyle(Color(hex: 0xa1a1aa))
                    }
                    HStack(spacing: 10) {
                        ForEach(SubApp.visible.prefix(4)) { a in Link(destination: a.url) { tile(a, big: false) } }
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .foregroundStyle(Color(hex: 0xf4f4f5))
        .containerBackground(for: .widget) { Color(hex: 0x141416) }
    }

    func tile(_ a: SubApp, big: Bool) -> some View {
        VStack(alignment: .leading, spacing: big ? 10 : 6) {
            ZStack {
                RoundedRectangle(cornerRadius: big ? 14 : 12, style: .continuous).fill(Color(hex: a.tint).opacity(0.18))
                    .frame(width: big ? 48 : 52, height: big ? 48 : 52)
                Lc(a.icon, size: big ? 24 : 26).foregroundStyle(Color(hex: a.tint))
            }
            if big { Spacer(minLength: 0) }
            Text(a.name).font(big ? .headline : .caption2.weight(.semibold)).lineLimit(1)
            if big { Text(a.subtitle).font(.caption2).foregroundStyle(Color(hex: 0xa1a1aa)).lineLimit(1) }
        }
        .frame(maxWidth: big ? .infinity : nil, maxHeight: big ? .infinity : nil, alignment: .leading)
    }
}

struct LauncherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HubLauncher", intent: LauncherConfig.self, provider: LauncherProvider()) { LauncherView(e: $0) }
            .configurationDisplayName("Lanceur")
            .description("Ouvre directement une appli Lamas.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Centre de contrôle / écran verrouillé / bouton Action

struct OpenControlConfig: ControlConfigurationIntent {
    static var title: LocalizedStringResource = "Appli Lamas"
    @Parameter(title: "Appli", default: .clios) var app: SubAppEnum
}

struct OpenAppControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "HubOpenControl", intent: OpenControlConfig.self) { cfg in
            ControlWidgetButton(action: OpenSubAppIntent(app: cfg.app)) {
                Label(cfg.app.app.name, systemImage: cfg.app == .clios ? "car.fill" : "square.grid.2x2")
            }
        }
        .displayName("Ouvrir une appli Lamas")
    }
}
