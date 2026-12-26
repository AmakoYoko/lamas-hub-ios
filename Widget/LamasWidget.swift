import WidgetKit
import SwiftUI
import AppIntents
import ActivityKit

// Widget générique et Live Activities : affichent ce que les serveurs des applis décrivent (Shared/LamasKit.swift).

struct LamasWidgetConfig: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Widget Lamas"
    static var description = IntentDescription("Affiche les infos fournies par une appli Lamas.")
    @Parameter(title: "Appli") var app: LamasAppEntity?
    @Parameter(title: "Vue", description: "Vue proposée par l'appli (facultatif)") var vue: String?
}

struct LamasEntry: TimelineEntry {
    let date: Date
    var app: SubApp?
    var data = J(nil)
    var loggedIn = true
    var stale = false
}

struct LamasProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LamasEntry {
        LamasEntry(date: .now, app: .logis, data: J(["titre": "Logis", "sous_titre": "Maison",
            "valeurs": [["libelle": "Salon", "valeur": "21", "unite": "°C"], ["libelle": "Humidité", "valeur": "48", "unite": "%"]],
            "jauge": ["libelle": "Batterie", "valeur": 72, "max": 100, "unite": "%"]]))
    }
    func snapshot(for c: LamasWidgetConfig, in context: Context) async -> LamasEntry {
        context.isPreview ? placeholder(in: context) : await load(c, context.family)
    }
    func timeline(for c: LamasWidgetConfig, in context: Context) async -> Timeline<LamasEntry> {
        let e = await load(c, context.family)
        let every = max(e.data["rafraichir"].dbl ?? 900, 300)
        return Timeline(entries: [e], policy: .after(.now.addingTimeInterval(every)))
    }

    func load(_ c: LamasWidgetConfig, _ family: WidgetFamily) async -> LamasEntry {
        guard let app = c.app?.app ?? SubApp.visible.first else { return LamasEntry(date: .now) }
        guard Hub.cookie(app.id) != nil else { return LamasEntry(date: .now, app: app, loggedIn: false) }
        let taille: String = switch family {
            case .systemSmall: "petit"
            case .systemMedium: "moyen"
            case .systemLarge: "grand"
            default: "verrou"
        }
        var q = "taille=\(taille)"
        if let v = c.vue?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed), !v.isEmpty { q += "&vue=\(v)" }
        let cacheKey = "widget.\(app.id).\(c.vue ?? "").\(taille)"
        do {
            let j = try await API(app: app).get("/api/hub/widget?\(q)")
            if let d = try? JSONSerialization.data(withJSONObject: j.v ?? [:]) { Shared.defaults.set(d, forKey: cacheKey) }
            return LamasEntry(date: .now, app: app, data: j)
        } catch APIError.unauthorized {
            return LamasEntry(date: .now, app: app, loggedIn: false)
        } catch {
            let cached = Shared.defaults.data(forKey: cacheKey).map(J.parse) ?? J(nil)
            return LamasEntry(date: .now, app: app, data: cached, stale: true)
        }
    }
}

struct LamasWidgetView: View {
    let e: LamasEntry
    @Environment(\.widgetFamily) var family
    var d: J { e.data }
    var tint: Color { Ton.color(d["couleur"].str, e.app) }
    var icon: String { d["icone"].str ?? e.app?.icon ?? "layout-grid" }
    var link: URL? {
        guard let a = e.app else { return nil }
        if let l = d["lien"].str {
            if l.contains("://") { return URL(string: l) }
        }
        return a.url
    }

    var body: some View {
        content
            .widgetURL(link)
            .containerBackground(for: .widget) { Color(hex: 0x141416) }
    }

    @ViewBuilder var content: some View {
        if e.app == nil {
            Text("Choisis une appli").font(.caption)
        } else if !e.loggedIn {
            VStack(spacing: 6) { Lc(icon, size: 24).foregroundStyle(tint); Text("Ouvre Lamas Hub pour te connecter").font(.caption2).multilineTextAlignment(.center) }
                .foregroundStyle(Color(hex: 0xf4f4f5))
        } else {
            switch family {
            case .accessoryInline: inline
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            default: system.foregroundStyle(Color(hex: 0xf4f4f5))
            }
        }
    }

    // Écran verrouillé
    var inline: some View {
        let v = d["valeurs"][0]
        return Text("\(d["titre"].str ?? e.app?.name ?? "") \(v["valeur"].str ?? "")\(v["unite"].str ?? "")")
    }
    @ViewBuilder var circular: some View {
        let g = d["jauge"]
        if let val = g["valeur"].dbl {
            Gauge(value: val, in: 0...(g["max"].dbl ?? 100)) { Lc(icon, size: 12) } currentValueLabel: { Text(Fmt.num(val)) }
                .gaugeStyle(.accessoryCircularCapacity)
        } else {
            VStack(spacing: 1) { Lc(icon, size: 14); Text(d["valeurs"][0]["valeur"].str ?? "—").font(.headline).minimumScaleFactor(0.5) }
        }
    }
    var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) { Lc(icon, size: 12); Text(d["titre"].str ?? e.app?.name ?? "").font(.caption.weight(.semibold)) }
            ForEach(Array(d["valeurs"].arr.prefix(2).enumerated()), id: \.offset) { _, v in
                Text("\(v["libelle"].str ?? "") \(v["valeur"].str ?? "—")\(v["unite"].str ?? "")").font(.caption2).lineLimit(1)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    // Écran d'accueil
    var system: some View {
        let nVal = family == .systemSmall ? 2 : (family == .systemMedium ? 4 : 6)
        let nLines = family == .systemLarge ? 6 : (family == .systemMedium ? 2 : 0)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Lc(icon, size: 14).foregroundStyle(tint)
                Text(d["titre"].str ?? e.app?.name ?? "").font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if e.stale { Lc("cloud-off", size: 11).foregroundStyle(Color(hex: 0x71717a)) }
            }
            if let s = d["sous_titre"].str { Text(s).font(.caption2).foregroundStyle(Color(hex: 0xa1a1aa)).lineLimit(1) }
            Spacer(minLength: 0)
            let vals = Array(d["valeurs"].arr.prefix(nVal))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: family == .systemSmall ? 1 : 2), alignment: .leading, spacing: 6) {
                ForEach(Array(vals.enumerated()), id: \.offset) { _, v in value(v, big: family == .systemSmall && vals.count == 1) }
            }
            if d["jauge"]["valeur"].exists { gauge(d["jauge"]) }
            if nLines > 0 {
                ForEach(Array(d["lignes"].arr.prefix(nLines).enumerated()), id: \.offset) { _, l in line(l) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    func value(_ v: J, big: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if let i = v["icone"].str { Lc(i, size: 11).foregroundStyle(Ton.color(v["ton"].str, e.app)) }
                Text(v["libelle"].str ?? "").font(.caption2).foregroundStyle(Color(hex: 0xa1a1aa)).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(v["valeur"].str ?? "—").font(.system(size: big ? 34 : 20, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(v["ton"].exists ? Ton.color(v["ton"].str, e.app) : Color(hex: 0xf4f4f5)).minimumScaleFactor(0.6).lineLimit(1)
                if let u = v["unite"].str { Text(u).font(.caption2).foregroundStyle(Color(hex: 0x71717a)) }
            }
        }
    }

    func gauge(_ g: J) -> some View {
        let pct = min(max((g["valeur"].dbl ?? 0) / max(g["max"].dbl ?? 100, 0.0001), 0), 1)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(g["libelle"].str ?? "").font(.caption2).foregroundStyle(Color(hex: 0xa1a1aa))
                Spacer()
                Text("\(Fmt.num(g["valeur"].dbl))\(g["unite"].str ?? "")").font(.caption2).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: 0x252529))
                    Capsule().fill(Ton.color(g["ton"].str, e.app)).frame(width: geo.size.width * pct)
                }
            }.frame(height: 6)
        }
    }

    func line(_ l: J) -> some View {
        HStack(spacing: 6) {
            Lc(l["icone"].str ?? "dot", size: 12).foregroundStyle(Ton.color(l["ton"].str, e.app))
            Text(l["texte"].str ?? "").font(.caption).lineLimit(1)
            Spacer(minLength: 4)
            if let s = l["detail"].str { Text(s).font(.caption2).foregroundStyle(Color(hex: 0xa1a1aa)).lineLimit(1) }
        }
    }
}

struct LamasWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LamasWidget", intent: LamasWidgetConfig.self, provider: LamasProvider()) { LamasWidgetView(e: $0) }
            .configurationDisplayName("Appli Lamas")
            .description("Infos fournies par l'appli choisie, mises à jour par son serveur.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: - Live Activity (écran verrouillé, Dynamic Island)

struct LamasLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LamasActivityAttributes.self) { ctx in
            LamasActivityView(ctx: ctx)
                .padding(14)
                .activityBackgroundTint(Color(hex: 0x141416).opacity(0.92))
                .activitySystemActionForegroundColor(Color(hex: 0xf4f4f5))
                .widgetURL(URL(string: "lamas://\(ctx.attributes.app)"))
        } dynamicIsland: { ctx in
            let s = ctx.state, tint = activityTint(ctx)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) { Lc(s.icone ?? "activity-square", size: 18).foregroundStyle(tint); Text(s.titre).font(.caption.weight(.semibold)).lineLimit(1) }
                }
                DynamicIslandExpandedRegion(.trailing) { trailing(s).font(.caption.weight(.semibold)).foregroundStyle(tint) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(s.etat).font(.subheadline.weight(.semibold))
                        if let d = s.detail { Text(d).font(.caption).foregroundStyle(Color(hex: 0xa1a1aa)) }
                        progress(s, tint)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Lc(s.icone ?? "activity-square", size: 14).foregroundStyle(tint)
            } compactTrailing: {
                trailing(s).font(.caption2.weight(.semibold)).foregroundStyle(tint).frame(maxWidth: 52)
            } minimal: {
                Lc(s.icone ?? "activity-square", size: 14).foregroundStyle(tint)
            }
            .widgetURL(URL(string: "lamas://\(ctx.attributes.app)"))
        }
    }
}

private func activityTint(_ ctx: ActivityViewContext<LamasActivityAttributes>) -> Color {
    Ton.color(ctx.state.ton ?? ctx.attributes.couleur, SubApp.find(ctx.attributes.app))
}

/// Compte à rebours si `fin`, sinon pourcentage, sinon état.
@ViewBuilder private func trailing(_ s: LamasActivityAttributes.ContentState) -> some View {
    if let f = s.fin, f > .now { Text(timerInterval: Date.now...f, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing) }
    else if let p = s.progression { Text("\(Int(p * 100)) %").monospacedDigit() }
    else { Text(s.etat).lineLimit(1) }
}

@ViewBuilder private func progress(_ s: LamasActivityAttributes.ContentState, _ tint: Color) -> some View {
    if let f = s.fin, let d = s.debut, f > d {
        ProgressView(timerInterval: d...f, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(tint)
    } else if let p = s.progression {
        ProgressView(value: p).tint(tint)
    }
}

struct LamasActivityView: View {
    let ctx: ActivityViewContext<LamasActivityAttributes>
    var body: some View {
        let s = ctx.state, t = activityTint(ctx)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.opacity(0.18)).frame(width: 36, height: 36)
                    Lc(s.icone ?? "activity-square", size: 20).foregroundStyle(t)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.titre).font(.caption.weight(.semibold)).foregroundStyle(Color(hex: 0xa1a1aa)).lineLimit(1)
                    Text(s.etat).font(.headline).lineLimit(1)
                }
                Spacer(minLength: 4)
                trailing(s).font(.title3.weight(.bold)).foregroundStyle(t)
            }
            if let d = s.detail { Text(d).font(.caption).foregroundStyle(Color(hex: 0xa1a1aa)).lineLimit(2) }
            progress(s, t)
        }
        .foregroundStyle(Color(hex: 0xf4f4f5))
    }
}
