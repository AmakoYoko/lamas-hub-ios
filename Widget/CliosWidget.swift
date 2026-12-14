import WidgetKit
import SwiftUI

struct CarEntry: TimelineEntry {
    let date: Date
    var loggedIn = true
    var online = false
    var fuel: Double?
    var volt: Double?
    var lowVolt: Double = 11.1
    var temp: Double?
    var city: String?
    var parkedAt: Date?
    var error = false
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> CarEntry {
        CarEntry(date: .now, online: false, fuel: 42, volt: 12.6, temp: 14, city: "Wittenheim", parkedAt: .now.addingTimeInterval(-3600))
    }
    func getSnapshot(in context: Context, completion: @escaping (CarEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(await load()) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CarEntry>) -> Void) {
        Task {
            let e = await load()
            completion(Timeline(entries: [e], policy: .after(.now.addingTimeInterval(e.online ? 5 * 60 : 15 * 60))))
        }
    }

    func load() async -> CarEntry {
        guard Shared.sessionCookie != nil else { return CarEntry(date: .now, loggedIn: false) }
        do {
            async let lkReq = API.shared.get("/api/last-known")
            async let navReq = API.shared.get("/api/car/nav-live")
            let lk = try await lkReq, nav = try await navReq
            let env = lk["env"]
            let p = nav["parking"].exists ? nav["parking"] : lk["parking"]
            return CarEntry(date: .now, online: nav["online"].bool ?? false, fuel: lk["fuel"].dbl, volt: env["voltage"].dbl,
                            lowVolt: env["battery"]["lowVolt"].dbl ?? 11.1, temp: env["temp"].dbl,
                            city: p["city"].str, parkedAt: Fmt.epoch(p["ts"].dbl))
        } catch APIError.unauthorized {
            return CarEntry(date: .now, loggedIn: false)
        } catch {
            return CarEntry(date: .now, error: true)
        }
    }
}

struct CarWidgetView: View {
    let e: CarEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            if !e.loggedIn {
                VStack(spacing: 6) { Lc("car", size: 26).foregroundStyle(T.accent); Text("Ouvre Lamas Hub pour te connecter").font(.caption).multilineTextAlignment(.center) }
            } else if family == .systemSmall { small } else { medium }
        }
        .foregroundStyle(Color(hex: 0xf4f4f5))
        .containerBackground(for: .widget) { Color(hex: 0x141416) }
        .widgetURL(URL(string: "lamas://clios"))
    }

    var status: some View {
        HStack(spacing: 5) {
            Circle().fill(e.online ? Color(hex: 0x32d74b) : Color(hex: 0x71717a)).frame(width: 7, height: 7)
            Text(e.online ? "En ligne" : "Garée").font(.caption2.weight(.semibold)).foregroundStyle(Color(hex: 0xa1a1aa))
            Spacer()
            Lc("car", size: 14).foregroundStyle(T.accent)
        }
    }

    func fuelBar(_ h: CGFloat = 6) -> some View {
        GeometryReader { g in
            let pct = min(max((e.fuel ?? 0) / 100, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x252529))
                Capsule().fill(pct < 0.15 ? AnyShapeStyle(Color(hex: 0xff453a)) : AnyShapeStyle(T.grad)).frame(width: g.size.width * pct)
            }
        }.frame(height: h)
    }

    var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            status
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Fmt.num(e.fuel)).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text("%").font(.footnote).foregroundStyle(Color(hex: 0x71717a))
            }
            fuelBar()
            HStack(spacing: 4) {
                Lc("battery", size: 12).foregroundStyle((e.volt ?? 13) <= e.lowVolt ? Color(hex: 0xff453a) : Color(hex: 0x32d74b))
                Text("\(Fmt.num(e.volt, 1)) V").font(.caption2).monospacedDigit()
                Spacer()
                if let t = e.temp { Text("\(Fmt.num(t)) °C").font(.caption2).foregroundStyle(Color(hex: 0xa1a1aa)) }
            }
        }
    }

    var medium: some View {
        HStack(spacing: 16) {
            small
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) { Lc("square-parking", size: 13).foregroundStyle(T.accent); Text("Parking").font(.caption2.weight(.semibold)).foregroundStyle(Color(hex: 0xa1a1aa)) }
                Spacer(minLength: 0)
                Text(e.online ? "En route" : (e.city ?? "—")).font(.headline).lineLimit(2)
                if let d = e.parkedAt, !e.online { Text(d, style: .relative).font(.caption).foregroundStyle(Color(hex: 0xa1a1aa)) }
                if e.error { Text("Serveur injoignable").font(.caption2).foregroundStyle(Color(hex: 0xffcc00)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct CliosWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CliosWidget", provider: Provider()) { CarWidgetView(e: $0) }
            .configurationDisplayName("Edison")
            .description("Essence, batterie et stationnement de la Clio.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
