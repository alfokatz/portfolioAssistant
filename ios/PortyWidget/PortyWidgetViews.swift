//
//  PortyWidgetViews.swift
//  PortyWidget
//
//  Vistas chico/mediano/grande del widget v2 (docs/specs/home-widget-v2-tech.md §3.5).
//  Paleta de DESIGN.md (assets con variante oscura), cifras tabulares, sin montos
//  ni valor total. `.privacySensitive()` en %, ticker, títulos, meta y preguntas; con
//  el sistema redactando se ve el texto aprobado `labels.redacted`.
//  Porty cuenta en una frase cómo viene la cartera (`lead` + `line` del ítem);
//  abajo el %, el gráfico hasta el borde y una pregunta para tocar.
//  Sin `v2` en el JSON (versión anterior de la app) = modo legado: solo cara,
//  período y %, más un texto propio que invita a abrir Porty.
//

import WidgetKit
import SwiftUI
import UIKit

// MARK: - Estilo

private enum Fonts {
    static func regular(_ size: CGFloat) -> Font { .custom("PlusJakartaSans-Regular", size: size) }
    static func medium(_ size: CGFloat) -> Font { .custom("PlusJakartaSans-Medium", size: size) }
    static func semibold(_ size: CGFloat) -> Font { .custom("PlusJakartaSans-SemiBold", size: size) }
}

private extension Color {
    static let portyBackground = Color("WidgetBackground")
    static let portyPrimary = Color("PortyTextPrimary")
    static let portySecondary = Color("PortyTextSecondary")
    static let widgetProfit = Color("PortyProfit")
    static let widgetLoss = Color("PortyLoss")
    static let widgetInset = Color("PortyInset")
    static let widgetWash = Color("PortyWash")
    static let widgetTile = Color("PortyTile")
    static let widgetTileLine = Color("PortyTileLine")
    static let widgetAsk = Color("PortyAsk")
    static let widgetAskText = Color("PortyAskText")
    static let widgetAccent = Color("PortyAccent")
    static let widgetOnAccent = Color("PortyOnAccent")
}

/// Margen de la vista. El gráfico lo descuenta para llegar al borde.
private let edge: CGFloat = 16

/// Un velo cálido arriba que se apaga hacia el fondo.
private struct WidgetBackdrop: View {
    var body: some View {
        LinearGradient(
            colors: [.widgetWash, .portyBackground], startPoint: .top, endPoint: .bottom)
    }
}

private extension View {
    /// iOS 17+: `containerBackground`; iOS 15/16: fondo + padding propio.
    @ViewBuilder
    func portyContainer() -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            self
                .padding(edge)
                .containerBackground(for: .widget) { WidgetBackdrop() }
        } else {
            self
                .padding(edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(WidgetBackdrop())
        }
    }
}

// MARK: - URLs (§3.4)

/// Solo caracteres de un id/plantilla: la URL nunca lleva texto libre.
private func safe(_ s: String) -> String {
    String(s.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
}

private func appURL(target: String, size: String, extra: String = "", age: Int? = nil) -> URL {
    var s = "porty-widget://open?homeWidget&target=\(target)&size=\(size)"
    if !extra.isEmpty { s += "&\(extra)" }
    if let age { s += "&age=\(age)" }
    return URL(string: s) ?? URL(string: "porty-widget://open?homeWidget&target=home")!
}

private func questionURL(_ q: FeedQuestion, size: String, age: Int?) -> URL {
    appURL(
        target: "question", size: size,
        extra: "q=\(safe(q.t))&ref=\(safe(q.ref))&src=\(safe(q.src))", age: age)
}

private func itemURL(
    _ item: FeedItem, nowMs: Double, size: String, rank: Int, age: Int?
) -> URL {
    var target = item.open?.target ?? "home"
    let allowed = ["news", "earnings", "teaser_news", "teaser_earnings", "home"]
    if !allowed.contains(target) { target = "home" }
    var parts: [String] = []
    if target == "news" || target == "earnings" {
        if let id = item.open?.id ?? item.id {
            parts.append("id=\(safe(id))")
            parts.append("rank=\(min(3, max(1, rank)))")
        } else {
            target = "home"
        }
    }
    // Un renglón de la cartera (lo que más se movió, la posición más grande,
    // un aviso): el id opaco con el que la app sabe qué detalle abrir.
    if target == "home", item.kind != "teaser", let id = item.id {
        parts.append("id=\(safe(id))")
    }
    if item.kind != "teaser" {
        parts.append("kind=\(safe(item.kind))")
        parts.append("prio=\(FeedPicker.prio(item, nowMs: nowMs))")
    }
    return appURL(target: target, size: size, extra: parts.joined(separator: "&"), age: age)
}

// MARK: - Datos derivados de la entrada

extension PortyEntry {
    var nowMs: Double { date.timeIntervalSince1970 * 1000 }

    /// Minutos desde `data_as_of` hasta la hora de esta entrada.
    var ageMinutes: Int? {
        guard let asOf = snapshot?.dataAsOfDate else { return nil }
        return max(0, Int(date.timeIntervalSince(asOf) / 60))
    }

    /// "tu cartera · hace 5 min". En modo legado, con textos propios del sistema.
    var ageLine: String? {
        guard let s = snapshot, let asOf = s.dataAsOf else { return nil }
        if let block = s.v2 {
            let age = FeedAge.text(sinceMs: asOf, nowMs: nowMs, labels: block.labels)
            let parts = [block.labels.yourPortfolio, age].compactMap { $0 }.filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        let minutes = max(0, Int((nowMs - asOf) / 60000))
        func tr(_ k: String, _ n: Int) -> String {
            NSLocalizedString(k, comment: "").replacingOccurrences(of: "{n}", with: String(n))
        }
        let age: String
        if minutes < 1 { age = tr("legacy_age_now", 0) }
        else if minutes < 60 { age = tr("legacy_age_min", minutes) }
        else if minutes < 60 * 24 { age = tr("legacy_age_h", minutes / 60) }
        else { age = tr("legacy_age_d", minutes / (60 * 24)) }
        return NSLocalizedString("legacy_your_portfolio", comment: "") + " · " + age
    }

    /// Solo "hace 5 min" (el grande lo junta con el período).
    var ageText: String? {
        guard let s = snapshot, let asOf = s.dataAsOf, let block = s.v2 else { return nil }
        return FeedAge.text(sinceMs: asOf, nowMs: nowMs, labels: block.labels)
    }

    /// Un texto del ítem con su `{age}` resuelto.
    func resolve(_ text: String?, _ item: FeedItem) -> String {
        guard let labels = snapshot?.v2?.labels else { return text ?? "" }
        let age = item.publishedAt.flatMap {
            FeedAge.text(sinceMs: $0, nowMs: nowMs, labels: labels)
        }
        return FeedAge.resolve(text, age: age) ?? ""
    }

    /// Lo que dice Porty: cómo viene la cartera y, si hay, una cosa más.
    /// Datos viejos: solo el aviso. Un snapshot anterior, sin `lead`: el título.
    func phrase(item: FeedItem?, hiddenCount: Int?) -> String {
        guard let block = snapshot?.v2 else { return legacyNote() }
        if isStale, let stale = block.labels.stale, !stale.isEmpty { return stale }
        var parts: [String] = []
        if let lead = block.lead { parts.append(lead) }
        if let item {
            let seg = FeedPicker.seg(item, nowMs: nowMs)
            if let line = seg.line {
                parts.append(resolve(line, item))
            } else if block.lead == nil {
                parts.append(resolve(seg.title, item))
            }
        } else if let n = hiddenCount {
            parts.append(hiddenCountText(n, block.labels) + ".")
        } else if block.lead == nil {
            parts.append(block.labels.noNews ?? "")
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// "Hoy" / "Último cierre", o "al 3 nov" si ya son datos viejos.
    var periodText: String? {
        guard let s = snapshot, let labels = s.labels else { return nil }
        if isStale { return labels.staleDate }
        return s.period == "last_close" ? labels.periodLastClose : labels.periodToday
    }

    var directionColor: Color {
        switch snapshot?.direction {
        case "up": return .widgetProfit
        case "down": return .widgetLoss
        default: return .portySecondary
        }
    }

    /// Cara de Porty: `mood` del v2; con datos viejos, neutral; en legado, por dirección.
    var mood: String {
        if isStale { return "neutral" }
        if let block = snapshot?.v2 { return block.mood }
        switch snapshot?.direction {
        case "up": return "happy"
        case "down": return "concerned"
        default: return "neutral"
        }
    }

    /// Un solo texto para VoiceOver del bloque del %. Nunca montos.
    var a11yLabel: String {
        guard let s = snapshot, s.isReady else { return messageText }
        var parts: [String] = []
        if s.v2 != nil, let v = s.a11yValue, !v.isEmpty {
            parts.append(v)
        } else {
            parts.append(s.changePctText ?? "")
            if let p = periodText { parts.append(p) }
        }
        if isStale, let p = periodText { parts.append(p) }
        if let a = ageLine { parts.append(a) }
        return parts.filter { !$0.isEmpty }.joined(separator: ". ")
    }

    var messageText: String {
        if let s = snapshot, s.state != "ready", let m = s.labels?.message, !m.isEmpty {
            return m
        }
        return NSLocalizedString("no_snapshot_message", comment: "")
    }

    var emptyTarget: String {
        snapshot?.state == "no_portfolio" ? "add_portfolio" : "app"
    }

    /// Cuenta de ítems del feed por tipo (para el render log y la galería).
    private func kindCounts(_ items: [FeedItem]) -> [String: Int] {
        var counts: [String: Int] = [
            "news": 0, "earnings": 0, "insight": 0, "mover": 0, "biggest": 0, "teaser": 0,
        ]
        for item in items where counts[item.kind] != nil { counts[item.kind]! += 1 }
        return counts
    }

    /// Qué se dibujó (§3.3): solo tipos y conteos, nunca ids, tickers ni textos.
    func renderFields(size: String) -> [String: Any] {
        guard let block = snapshot?.v2 else { return [:] }
        let live = FeedPicker.live(block, nowMs: nowMs)
        var f: [String: Any] = ["live": live.count]
        var shown: [FeedItem] = []
        switch size {
        case "small":
            switch FeedPicker.small(block, nowMs: nowMs) {
            case .item(let i):
                f["line"] = (i.kind == "news" || i.kind == "earnings") ? "dated" : "insight"
            case .chart: f["line"] = "chart"
            case .hiddenCount: f["line"] = "hidden_count"
            case .noNews: f["line"] = "none"
            }
            return f
        case "medium":
            let pick = FeedPicker.medium(block, nowMs: nowMs, cursor: nil)
            if let item = pick.item {
                shown = [item]
                f["shown_kind"] = item.kind
                f["shown_prio"] = FeedPicker.prio(item, nowMs: nowMs)
            }
        default:
            shown = FeedPicker.large(block, nowMs: nowMs).tiles
        }
        f["kinds"] = kindCounts(shown)
        // Campos de la ampliación, que la app sigue leyendo.
        f["news"] = shown.filter { $0.kind == "news" }.count
        f["earnings"] = shown.filter { $0.kind == "earnings" }.count
        var teaser = "none"
        if let t = shown.first(where: { $0.kind == "teaser" }) {
            teaser = (t.open?.target == "teaser_earnings") ? "earnings" : "news"
        }
        f["teaser"] = teaser
        return f
    }
}

// MARK: - Raíz

struct PortyWidgetView: View {
    let entry: PortyEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let size: String = {
            switch family {
            case .systemLarge: return "large"
            case .systemMedium: return "medium"
            default: return "small"
            }
        }()
        Group {
            if let s = entry.snapshot, s.isReady {
                switch family {
                case .systemLarge: LargeReadyView(entry: entry, snapshot: s)
                case .systemMedium: MediumReadyView(entry: entry, snapshot: s)
                default: SmallReadyView(entry: entry, snapshot: s)
                }
            } else {
                MessageView(entry: entry)
            }
        }
        .portyContainer()
        .widgetURL(rootURL(size: size))
    }

    /// Chico: el `open` del ítem de su línea; con gráfico o línea oculta, la Home.
    private func rootURL(size: String) -> URL {
        guard let s = entry.snapshot, s.isReady else {
            return appURL(target: entry.emptyTarget, size: size, age: entry.ageMinutes)
        }
        if size == "small", let block = s.v2,
           case .item(let item) = FeedPicker.small(block, nowMs: entry.nowMs) {
            return itemURL(item, nowMs: entry.nowMs, size: size, rank: 1, age: entry.ageMinutes)
        }
        return appURL(target: "home", size: size, age: entry.ageMinutes)
    }
}

// MARK: - Piezas

private struct FaceView: View {
    let mood: String
    let side: CGFloat

    /// Las caras contenta/preocupada las exporta la herramienta de Dart. Hasta
    /// que estén en el catálogo se usa la cara normal.
    private var assetName: String {
        let name: String
        switch mood {
        case "happy": name = "PortyAvatarHappy"
        case "concerned": name = "PortyAvatarConcerned"
        default: name = "PortyAvatar"
        }
        if name != "PortyAvatar", UIImage(named: name) == nil { return "PortyAvatar" }
        return name
    }

    var body: some View {
        Image(assetName)
            .resizable()
            .scaledToFit()
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

private struct ItemIcon: View {
    let icon: String?
    let kind: String

    private var symbol: String {
        switch icon ?? kind {
        case "calendar", "earnings": return "calendar"
        case "news", "teaser": return "newspaper"
        case "pie", "insight", "biggest": return "chart.pie"
        case "chart", "mover": return "chart.line.uptrend.xyaxis"
        default: return "newspaper"
        }
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.portySecondary)
            .frame(width: 16)
            .accessibilityHidden(true)
    }
}

/// Logo de la empresa en un círculo; sin logo, su inicial (o el ícono, si la
/// tarjeta no habla de una empresa).
private struct LogoView: View {
    let item: FeedItem
    let side: CGFloat

    private var image: UIImage? {
        guard let raw = item.logo, let data = Data(base64Encoded: raw) else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.widgetInset
                    if let initial = item.tag?.first {
                        Text(String(initial))
                            .font(Fonts.semibold(side * 0.46))
                            .foregroundColor(.portyPrimary)
                    } else {
                        ItemIcon(icon: item.icon, kind: item.kind)
                    }
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .privacySensitive()
        .accessibilityHidden(true)
    }
}

/// Botón de pregunta: un toque abre el chat con la pregunta ya enviada
/// (resuelta en la app por `ref`).
private struct AskButton: View {
    let q: FeedQuestion
    let size: String
    let age: Int?
    var fullWidth = false

    var body: some View {
        Link(destination: questionURL(q, size: size, age: age)) {
            HStack(spacing: 8) {
                Text(q.text)
                    .font(Fonts.semibold(fullWidth ? 14 : 12.5))
                    .foregroundColor(.widgetAskText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
                    .privacySensitive()
                if fullWidth { Spacer(minLength: 0) }
                Image(systemName: "arrow.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.widgetOnAccent)
                    .frame(width: 22, height: 22)
                    .background(Color.widgetAccent)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
            }
            .padding(.leading, fullWidth ? 14 : 12)
            .padding(.trailing, fullWidth ? 9 : 6)
            .padding(.vertical, fullWidth ? 9 : 5)
            .background(Color.widgetAsk)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityLabel(q.text)
    }
}

/// Gráfico del día normalizado [0,1]: la línea y un relleno que se apaga hacia
/// abajo. Sin ejes ni números: es una forma, no un valor.
private struct ChartArea: View {
    let chart: FeedChart
    let color: Color

    private func line(_ size: CGSize) -> Path {
        let inset: CGFloat = 2
        let last = CGFloat(max(1, chart.points.count - 1))
        return Path { p in
            for (i, v) in chart.points.enumerated() {
                let x = size.width * CGFloat(i) / last
                let y = inset + (size.height - 2 * inset) * (1 - CGFloat(min(1, max(0, v))))
                if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
        }
    }

    private func area(_ size: CGSize) -> Path {
        var p = line(size)
        p.addLine(to: CGPoint(x: size.width, y: size.height))
        p.addLine(to: CGPoint(x: 0, y: size.height))
        p.closeSubpath()
        return p
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                area(geo.size)
                    .fill(LinearGradient(
                        colors: [color.opacity(0.22), color.opacity(0)],
                        startPoint: .top, endPoint: .bottom))
                line(geo.size)
                    .stroke(color, style: StrokeStyle(
                        lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

private func hiddenCountText(_ n: Int, _ labels: FeedLabels) -> String {
    let template = n == 1 ? labels.hiddenCountOne : labels.hiddenCountOther
    return (template ?? "").replacingOccurrences(of: "{n}", with: String(n))
}

private func legacyNote() -> String {
    NSLocalizedString("legacy_open_porty", comment: "")
}

private struct PctText: View {
    let entry: PortyEntry
    let snapshot: WidgetSnapshot
    let size: CGFloat

    var body: some View {
        Text(snapshot.changePctText ?? "")
            .font(Fonts.semibold(size))
            .monospacedDigit()
            .foregroundColor(entry.directionColor)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .privacySensitive()
            .opacity(entry.isStale ? 0.5 : 1)
    }
}

private struct PeriodText: View {
    let text: String?

    var body: some View {
        if let text, !text.isEmpty {
            Text(text)
                .font(Fonts.medium(11.5))
                .foregroundColor(.portySecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// La frase de Porty. Con el teléfono bloqueado, el texto aprobado.
private struct PhraseText: View {
    let text: String
    let redactedText: String?
    let size: CGFloat
    let lines: Int
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        if redaction.contains(.privacy), let redactedText {
            label(redactedText)
        } else {
            label(text).privacySensitive()
        }
    }

    private func label(_ value: String) -> some View {
        Text(value)
            .font(Fonts.semibold(size))
            .foregroundColor(.portyPrimary)
            .lineLimit(lines)
            .minimumScaleFactor(0.8)
            .multilineTextAlignment(.leading)
    }
}

private extension PortyEntry {
    /// El gráfico, si hay uno que dibujar.
    var chart: FeedChart? {
        guard let chart = snapshot?.v2?.chart, chart.isDrawable else { return nil }
        return chart
    }

    func a11y(phrase: String) -> String {
        [phrase, a11yLabel].filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

// MARK: - Chico

private struct SmallReadyView: View {
    let entry: PortyEntry
    let snapshot: WidgetSnapshot

    /// Con algo cercano, esa novedad; si no, cómo viene la cartera.
    private var phrase: String {
        guard let block = snapshot.v2 else { return legacyNote() }
        if entry.isStale { return entry.phrase(item: nil, hiddenCount: nil) }
        switch FeedPicker.small(block, nowMs: entry.nowMs) {
        case .item(let item):
            let seg = FeedPicker.seg(item, nowMs: entry.nowMs)
            return entry.resolve(seg.line ?? seg.short ?? seg.title, item)
        case .hiddenCount(let n):
            return hiddenCountText(n, block.labels)
        case .chart, .noNews:
            return entry.phrase(item: nil, hiddenCount: nil)
        }
    }

    var body: some View {
        let text = phrase
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                FaceView(mood: entry.mood, side: 34)
                if let chart = entry.chart {
                    ChartArea(chart: chart, color: entry.directionColor)
                        .frame(height: 28)
                        .opacity(entry.isStale ? 0.5 : 1)
                        .padding(.trailing, -edge)
                } else {
                    Spacer(minLength: 0)
                }
            }
            Spacer(minLength: 2)
            PctText(entry: entry, snapshot: snapshot, size: 28)
            PeriodText(text: entry.periodText)
            Spacer(minLength: 2)
            PhraseText(
                text: text, redactedText: snapshot.v2?.labels.redacted, size: 12.5, lines: 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.a11y(phrase: text))
    }
}

// MARK: - Mediano

private struct MediumReadyView: View {
    let entry: PortyEntry
    let snapshot: WidgetSnapshot

    var body: some View {
        // Sin botón "siguiente": siempre lo más importante (cursor nil).
        let pick = snapshot.v2.map { FeedPicker.medium($0, nowMs: entry.nowMs, cursor: nil) }
        let text = entry.phrase(item: pick?.item, hiddenCount: pick?.hiddenCount)
        VStack(alignment: .leading, spacing: 6) {
            header(text: text, item: pick?.item)
            HStack(alignment: .center, spacing: 14) {
                PctText(entry: entry, snapshot: snapshot, size: 32)
                    .layoutPriority(1)
                if let chart = entry.chart {
                    ChartArea(chart: chart, color: entry.directionColor)
                        .frame(minHeight: 18, maxHeight: 44)
                        .opacity(entry.isStale ? 0.5 : 1)
                        .padding(.trailing, -edge)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .frame(maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.a11yLabel)
            HStack(alignment: .center, spacing: 10) {
                PeriodText(text: entry.periodText)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if let q = pick?.question {
                    AskButton(q: q, size: "medium", age: entry.ageMinutes)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Cara y frase. Si la frase cuenta una novedad, un toque la abre.
    @ViewBuilder
    private func header(text: String, item: FeedItem?) -> some View {
        let content = HStack(alignment: .center, spacing: 10) {
            FaceView(mood: entry.mood, side: 40)
            PhraseText(
                text: text, redactedText: snapshot.v2?.labels.redacted, size: 14.5, lines: 2)
            Spacer(minLength: 0)
        }
        if let item, !entry.isStale, FeedPicker.seg(item, nowMs: entry.nowMs).line != nil {
            Link(destination: itemURL(
                item, nowMs: entry.nowMs, size: "medium", rank: 1, age: entry.ageMinutes)) {
                content.contentShape(Rectangle())
            }
        } else {
            content
        }
    }
}

// MARK: - Grande

private struct LargeReadyView: View {
    let entry: PortyEntry
    let snapshot: WidgetSnapshot

    private var periodAndAge: String {
        [entry.periodText, entry.ageText]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    var body: some View {
        let block = snapshot.v2
        let pick = block.map { FeedPicker.large($0, nowMs: entry.nowMs) }
        let tiles = pick?.tiles ?? []
        let question = tiles.first?.q ?? block?.questions.fallback ?? pick?.questions.first
        let text = entry.phrase(item: tiles.first, hiddenCount: pick?.hiddenCount)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                FaceView(mood: entry.mood, side: 46)
                PhraseText(
                    text: text, redactedText: block?.labels.redacted, size: 16, lines: 3)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PctText(entry: entry, snapshot: snapshot, size: 34)
                    .layoutPriority(1)
                PeriodText(text: periodAndAge)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.a11yLabel)
            if let chart = entry.chart {
                ChartArea(chart: chart, color: entry.directionColor)
                    .frame(minHeight: 40, maxHeight: 130)
                    .opacity(entry.isStale ? 0.5 : 1)
                    .padding(.horizontal, -edge)
            }
            if entry.chart == nil { Spacer(minLength: 0) }
            if !tiles.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(tiles.enumerated()), id: \.offset) { index, item in
                        Tile(entry: entry, item: item, rank: index + 1)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if let question {
                AskButton(q: question, size: "large", age: entry.ageMinutes, fullWidth: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Tarjeta del grande: de quién habla, cuánto o cuándo, y qué pasó. Un toque
/// la abre.
private struct Tile: View {
    let entry: PortyEntry
    let item: FeedItem
    let rank: Int

    private var valueColor: Color {
        switch item.dir {
        case "up": return .widgetProfit
        case "down": return .widgetLoss
        default: return .portySecondary
        }
    }

    var body: some View {
        let seg = FeedPicker.seg(item, nowMs: entry.nowMs)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Link(destination: itemURL(
            item, nowMs: entry.nowMs, size: "large", rank: rank, age: entry.ageMinutes)) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    LogoView(item: item, side: 24)
                    Text(item.name ?? item.tag ?? "")
                        .font(Fonts.semibold(13))
                        .foregroundColor(.portyPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .privacySensitive()
                    Spacer(minLength: 0)
                    Text(entry.resolve(seg.value, item))
                        .font(Fonts.semibold(11.5))
                        .monospacedDigit()
                        .foregroundColor(valueColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .layoutPriority(1)
                        .privacySensitive()
                }
                Text(entry.resolve(seg.note ?? seg.title, item))
                    .font(Fonts.medium(12))
                    .foregroundColor(.portySecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.9)
                    .multilineTextAlignment(.leading)
                    .privacySensitive()
            }
            .padding(11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.widgetTile)
            .clipShape(shape)
            .overlay(shape.stroke(Color.widgetTileLine, lineWidth: 1))
        }
        .accessibilityLabel(entry.resolve(item.a11y ?? seg.title, item))
    }
}

// MARK: - Sin datos

/// signed_out / no_portfolio / sin snapshot: Porty + el mensaje.
private struct MessageView: View {
    let entry: PortyEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FaceView(mood: "neutral", side: family == .systemSmall ? 30 : 36)
            Text(entry.messageText)
                .font(Fonts.medium(family == .systemSmall ? 13 : 15))
                .foregroundColor(.portyPrimary)
                .lineLimit(4)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.messageText)
    }
}

// MARK: - Previews (datos ficticios, sin montos)

struct PortyWidgetPreviews: PreviewProvider {
    static var previews: some View {
        let now = Date()
        var hidden = WidgetSnapshot.sample(now: now)
        hidden.v2?.positionsHidden = true
        return Group {
            ForEach([WidgetFamily.systemSmall, .systemMedium, .systemLarge], id: \.self) { family in
                PortyWidgetView(entry: PortyEntry(date: now, snapshot: .sample(now: now)))
                    .previewContext(WidgetPreviewContext(family: family))
                PortyWidgetView(entry: PortyEntry(date: now, snapshot: .sample(now: now)))
                    .previewContext(WidgetPreviewContext(family: family))
                    .environment(\.colorScheme, .dark)
                PortyWidgetView(entry: PortyEntry(date: now, snapshot: hidden))
                    .previewContext(WidgetPreviewContext(family: family))
            }
        }
    }
}
