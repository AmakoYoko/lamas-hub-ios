import SwiftUI

// Rendu Markdown léger des réponses de Claude, avec les blocs spéciaux de Palabre :
// ```question (boutons), ```carte (cartes visuelles), ```attente (carte d'attente).

enum MDPart: Identifiable {
    case heading(Int, String), para(String), bullet(String, Int), number(String, String), code(String, String), quote(String), rule, table([[String]])
    var id: String { "\(self)" }
}

enum MD {
    static func parse(_ src: String) -> [MDPart] {
        var out: [MDPart] = []
        var lines = src.components(separatedBy: "\n")[...]
        var para: [String] = []
        func flush() { if !para.isEmpty { out.append(.para(para.joined(separator: "\n"))); para = [] } }
        while let l = lines.first {
            lines = lines.dropFirst()
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                flush()
                let lang = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var body: [String] = []
                while let n = lines.first, !n.trimmingCharacters(in: .whitespaces).hasPrefix("```") { body.append(n); lines = lines.dropFirst() }
                lines = lines.dropFirst()
                out.append(.code(lang, body.joined(separator: "\n")))
            } else if t.isEmpty { flush() }
            else if let m = t.firstMatch(of: #/^(#{1,6})\s+(.*)$/#) { flush(); out.append(.heading(m.1.count, String(m.2))) }
            else if t == "---" || t == "***" { flush(); out.append(.rule) }
            else if t.hasPrefix(">") { flush(); out.append(.quote(String(t.drop { $0 == ">" || $0 == " " }))) }
            else if let m = l.firstMatch(of: #/^(\s*)[-*+]\s+(.*)$/#) { flush(); out.append(.bullet(String(m.2), m.1.count / 2)) }
            else if let m = t.firstMatch(of: #/^(\d+)[.)]\s+(.*)$/#) { flush(); out.append(.number(String(m.1), String(m.2))) }
            else if t.hasPrefix("|") {
                flush()
                var rows = [t]
                while let n = lines.first, n.trimmingCharacters(in: .whitespaces).hasPrefix("|") { rows.append(n.trimmingCharacters(in: .whitespaces)); lines = lines.dropFirst() }
                let cells = rows.filter { !$0.contains("---") }.map { $0.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) } }
                out.append(.table(cells))
            } else { para.append(l) }
        }
        flush()
        return out
    }

    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

struct MarkdownView: View {
    let text: String
    let live: Bool
    let send: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MD.parse(text).enumerated()), id: \.offset) { _, p in part(p) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder func part(_ p: MDPart) -> some View {
        switch p {
        case .heading(let n, let t): Text(MD.inline(t)).font(n <= 1 ? .title3.bold() : n == 2 ? .headline : .subheadline.bold()).padding(.top, 4)
        case .para(let t): Text(MD.inline(t)).textSelection(.enabled)
        case .bullet(let t, let lvl):
            HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•").foregroundStyle(S.text2); Text(MD.inline(t)) }.padding(.leading, CGFloat(lvl) * 16)
        case .number(let n, let t):
            HStack(alignment: .firstTextBaseline, spacing: 6) { Text("\(n).").foregroundStyle(S.text2).monospacedDigit(); Text(MD.inline(t)) }
        case .quote(let t): Text(MD.inline(t)).foregroundStyle(S.text2).padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(S.line).frame(width: 3) }
        case .rule: Divider()
        case .table(let rows): TableView(rows: rows)
        case .code(let lang, let body):
            switch lang {
            case "question": QuestionCard(json: J.parse(Data(body.utf8)), live: true, send: send)
            case "carte": CarteView(c: J.parse(Data(body.utf8)), send: send)
            case "attente":
                let w = J.parse(Data(body.utf8))
                HStack(spacing: 12) {
                    Lc("hourglass", size: 20).foregroundStyle(S.warn)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w["titre"].str ?? "En attente").font(.subheadline.weight(.semibold))
                        if let d = w["detail"].str { Text(d).font(.caption).foregroundStyle(S.text2) }
                    }
                }
                .socleCard(14)
            default:
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(body).font(.caption.monospaced()).textSelection(.enabled).padding(12)
                }
                .background(S.card2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

struct TableView: View {
    let rows: [[String]]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                ForEach(rows.indices, id: \.self) { i in
                    GridRow { ForEach(rows[i].indices, id: \.self) { k in Text(MD.inline(rows[i][k])).font(i == 0 ? .caption.bold() : .caption) } }
                    if i == 0 { Divider() }
                }
            }
            .padding(12)
        }
        .background(S.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Questions à choix

struct QuestionCard: View {
    let json: J
    let live: Bool
    let send: (String) -> Void
    @State private var picked: [Int: Set<String>] = [:]
    @State private var other: [Int: String] = [:]
    @State private var sent = false

    var qs: [J] { json["questions"].arr }

    func answer(_ i: Int) -> String? {
        let o = other[i]?.trimmingCharacters(in: .whitespaces) ?? ""
        if !o.isEmpty { return o }
        let p = picked[i] ?? []
        return p.isEmpty ? nil : p.sorted().joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(qs.indices, id: \.self) { i in
                let q = qs[i]
                VStack(alignment: .leading, spacing: 8) {
                    Text(q["q"].str ?? "").font(.subheadline.weight(.semibold))
                    let opts = q["type"].str == "yesno" ? ["Oui", "Non"] : q["options"].arr.compactMap(\.str)
                    FlowLayout(spacing: 8) {
                        ForEach(opts, id: \.self) { o in
                            let on = picked[i]?.contains(o) ?? false
                            Button {
                                haptic()
                                if q["type"].str == "multi" { picked[i, default: []].formSymmetricDifference([o]) } else { picked[i] = [o] }
                                other[i] = nil
                            } label: {
                                Text(o).font(.subheadline).padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(on ? Color.accentColor : S.card2, in: Capsule())
                                    .foregroundStyle(on ? .white : S.text)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if q["autre"].bool ?? false {
                        TextField("Autre…", text: Binding(get: { other[i] ?? "" }, set: { other[i] = $0 }))
                            .padding(8).background(S.card2, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            Button {
                sent = true
                send(qs.indices.map { "\(qs[$0]["q"].str ?? "") → \(answer($0) ?? "")" }.joined(separator: "\n"))
            } label: {
                Text(sent ? "Envoyé" : "Répondre").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(sent || !qs.indices.allSatisfy { answer($0) != nil })
        }
        .socleCard()
        .disabled(!live)
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > w, x > 0 { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing; row = max(row, s.height); maxX = max(maxX, x)
        }
        return CGSize(width: min(maxX, w), height: y + row)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > b.maxX, x > b.minX { x = b.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += s.width + spacing; row = max(row, s.height)
        }
    }
}

// MARK: - Cartes

struct CarteView: View {
    let c: J
    let send: (String) -> Void
    /// Écrans distants : actions `appel` (API) et `ouvre` (autre écran).
    var act: ((J) -> Void)? = nil

    func tone(_ t: String?) -> Color {
        switch t { case "ok": return S.ok; case "warn": return S.warn; case "err": return S.err; case "info": return S.info; default: return S.text2 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let t = c["titre"].str {
                HStack(spacing: 8) {
                    Lci(name: c["icone"].str, fallback: "layout-dashboard", size: 16).foregroundStyle(c["ton"].exists ? tone(c["ton"].str) : Color.accentColor)
                    Text(t).font(.headline)
                }
            }
            ForEach(c["briques"].arr.indices, id: \.self) { i in brique(c["briques"][i]) }
        }
        .socleCard()
    }

    @ViewBuilder func brique(_ b: J) -> some View {
        switch b["type"].str {
        case "stats":
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it[0].str ?? "").font(.caption).foregroundStyle(S.text2)
                        Text(it[1].str ?? "").font(.headline).foregroundStyle(it[2].exists ? tone(it[2].str) : S.text)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    .background(S.card2, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        case "liste":
            VStack(alignment: .leading, spacing: 6) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    let txt = it.str ?? it[0].str ?? ""
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(it[1].exists ? tone(it[1].str) : S.text3).frame(width: 6, height: 6)
                        Text(MD.inline(txt)).font(.subheadline)
                    }
                }
            }
        case "tableau":
            TableView(rows: [b["colonnes"].arr.compactMap(\.str)] + b["lignes"].arr.map { $0.arr.map { $0.str ?? "" } })
        case "alerte":
            HStack(alignment: .top, spacing: 8) {
                Lc("triangle-alert", size: 15).foregroundStyle(tone(b["ton"].str ?? "warn"))
                Text(MD.inline(b["texte"].str ?? "")).font(.subheadline)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(tone(b["ton"].str ?? "warn").opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        case "etapes":
            VStack(alignment: .leading, spacing: 8) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    let st = it[1].str ?? "attente"
                    HStack(spacing: 10) {
                        Lc(st == "ok" ? "circle-check" : st == "err" ? "circle-x" : st == "encours" ? "loader" : "circle", size: 16)
                            .foregroundStyle(st == "ok" ? S.ok : st == "err" ? S.err : st == "encours" ? Color.accentColor : S.text3)
                        Text(it[0].str ?? "").font(.subheadline).foregroundStyle(st == "attente" ? S.text2 : S.text)
                    }
                }
            }
        case "jauge":
            VStack(alignment: .leading, spacing: 10) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    let v = it[1].dbl ?? 0, mx = max(it[2].dbl ?? 100, 0.0001)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(it[0].str ?? "").font(.caption); Spacer(); Text("\(Fmt.num(v, v < 10 ? 1 : 0)) / \(Fmt.num(mx)) \(it[3].str ?? "")").font(.caption).foregroundStyle(S.text2) }
                        ProgressView(value: min(v / mx, 1)).tint(it[4].exists ? tone(it[4].str) : Color.accentColor)
                    }
                }
            }
        case "texte": Text(MD.inline(b["texte"].str ?? "")).font(.subheadline)
        case "lien":
            VStack(alignment: .leading, spacing: 6) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    if let u = it[1].str.flatMap(URL.init(string:)) {
                        Link(destination: u) { Label { Text(it[0].str ?? u.absoluteString) } icon: { Lc("external-link", size: 14) } }.font(.subheadline)
                    }
                }
            }
        case "actions":
            FlowLayout(spacing: 8) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    Button {
                        haptic()
                        if let act, it["appel"].exists || it["ouvre"].exists { act(it) } else { send(it["envoie"].str ?? it["label"].str ?? "") }
                    } label: {
                        HStack(spacing: 6) { if let ic = it["icone"].str { Lci(name: ic, size: 14) }; Text(it["label"].str ?? "") }
                    }
                    .buttonStyle(.bordered).tint(it["ton"].exists ? tone(it["ton"].str) : Color.accentColor)
                }
            }
        case "nav":
            VStack(spacing: 0) {
                ForEach(b["items"].arr.indices, id: \.self) { i in
                    let it = b["items"][i]
                    Button { haptic(); act?(it) } label: {
                        HStack(spacing: 12) {
                            Lci(name: it["icone"].str, fallback: "chevron-right", size: 18).foregroundStyle(it["ton"].exists ? tone(it["ton"].str) : Color.accentColor).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(it["titre"].str ?? "").font(.subheadline.weight(.medium)).foregroundStyle(S.text)
                                if let sub = it["sous"].str { Text(sub).font(.caption).foregroundStyle(S.text2) }
                            }
                            Spacer()
                            if let v = it["valeur"].str { Text(v).font(.subheadline).foregroundStyle(S.text2) }
                            if it["ouvre"].exists { Lc("chevron-right", size: 14).foregroundStyle(S.text3) }
                        }
                        .padding(.vertical, 9).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if i < b["items"].arr.count - 1 { Divider().padding(.leading, 36) }
                }
            }
        case "image":
            if let u = b["src"].str.flatMap(URL.init(string:)) {
                AsyncImage(url: u) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        default:
            EmptyView()
        }
    }
}
