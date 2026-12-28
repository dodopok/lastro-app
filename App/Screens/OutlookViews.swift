import Charts
import LastroKit
import SwiftUI

extension Color {
    /// "#0c5a56", como vem do servidor.
    init(css: String?) { self.init(hex: UInt32((css ?? "").drop { $0 == "#" }, radix: 16) ?? 0x4E6664) }
}

// MARK: - A curva do saldo

/// O que já foi, cheio. O que deve vir, tracejado. O dedo lê um dia de cada vez.
struct BalanceCurve: View {
    var outlook: Outlook
    var spend: Money
    @Binding var day: Int?
    @Environment(\.accessibilityReduceMotion) private var still

    private var days: [Outlook.Point] { outlook.days }
    private var last: Int { max(days.count - 1, 1) }
    private var at: Int { min(max(day ?? outlook.now, 0), days.count - 1) }
    private func before(_ i: Int) -> Double { days[i].balance.reais }
    private func after(_ i: Int) -> Double { before(i) - (i > outlook.now ? spend.reais : 0) }
    private var top: Double { max(1, days.map(\.balance.reais).max() ?? 1) }
    private var floor: Double { min(0, days.indices.map(after).min() ?? 0) }

    var body: some View {
        VStack(spacing: 6) {
            Chart {
                past
                if spend.cents > 0 { untouched }
                future
                marks
                cursor
            }
            .chartXScale(domain: 0...last)
            .chartYScale(domain: floor...(top * 1.08))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .chartXSelection(value: $day)
            .frame(height: 150)
            .animation(still ? nil : Motion.number, value: spend)
            HStack {
                Text(days[0].day.short)
                Spacer()
                Text(at == outlook.now ? "hoje" : days[at].day.short).fontWeight(.semibold).foregroundStyle(.white)
                Spacer()
                Text("\(outlook.nextName), \(outlook.next.short)").lineLimit(1)
            }
            .font(.body(13)).foregroundStyle(Tone.onDark)
        }
        .sensoryFeedback(.selection, trigger: day)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Saldo dia a dia, de \(days[0].day.long) a \(days[days.count - 1].day.long)")
        .accessibilityValue("\(days[at].day.long): \(BRL.rounded(Money(reais: after(at))))")
        .accessibilityAdjustableAction { way in
            switch way {
            case .increment: day = min(at + 1, days.count - 1)
            case .decrement: day = max(at - 1, 0)
            @unknown default: break
            }
        }
    }

    @ChartContentBuilder
    private var past: some ChartContent {
        ForEach(0...outlook.now, id: \.self) { i in
            AreaMark(x: .value("Dia", i), yStart: .value("Zero", 0.0), yEnd: .value("Saldo", before(i))).foregroundStyle(Tone.darkTile)
        }
        ForEach(0...outlook.now, id: \.self) { i in
            LineMark(x: .value("Dia", i), y: .value("Saldo", before(i)), series: .value("Linha", "foi")).foregroundStyle(Tone.wave)
        }
        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }

    /// Como seria sem o gasto do "e se".
    @ChartContentBuilder
    private var untouched: some ChartContent {
        ForEach(outlook.now..<days.count, id: \.self) { i in
            LineMark(x: .value("Dia", i), y: .value("Saldo", before(i)), series: .value("Linha", "sem gastar")).foregroundStyle(Color(hex: 0x5F938D))
        }
        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
    }

    @ChartContentBuilder
    private var future: some ChartContent {
        ForEach(outlook.now..<days.count, id: \.self) { i in
            LineMark(x: .value("Dia", i), y: .value("Saldo", after(i)), series: .value("Linha", "vem")).foregroundStyle(spend.cents > 0 ? .white : Tone.onDark)
        }
        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 5]))
        PointMark(x: .value("Dia", days.count - 1), y: .value("Saldo", after(days.count - 1)))
            .symbolSize(0)
            .annotation(position: .top, alignment: .trailing, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                Text(BRL.rounded(Money(reais: after(days.count - 1)))).font(.body(14, .bold)).foregroundStyle(.white)
            }
    }

    @ChartContentBuilder
    private var marks: some ChartContent {
        RuleMark(y: .value("Zero", 0.0)).foregroundStyle(Tone.darkLine).lineStyle(StrokeStyle(lineWidth: 1))
        ForEach(days.indices.filter { days[$0].mark != nil }, id: \.self) { i in
            PointMark(x: .value("Dia", i), y: .value("Zero", 0.0)).symbolSize(28).foregroundStyle(days[i].mark == "entrada" ? .white : Tone.orangeSoft)
        }
    }

    @ChartContentBuilder
    private var cursor: some ChartContent {
        RuleMark(x: .value("Dia", at)).foregroundStyle(Tone.onDark).lineStyle(StrokeStyle(lineWidth: 1))
        PointMark(x: .value("Dia", at), y: .value("Saldo", after(at))).symbolSize(190).foregroundStyle(Tone.petrol)
        PointMark(x: .value("Dia", at), y: .value("Saldo", after(at))).symbolSize(90).foregroundStyle(.white)
    }
}

struct WhatIfRow: View {
    var tests: [Outlook.Test]
    /// Em centavos. Vazio quando nada está escolhido.
    @Binding var spend: Int?

    var body: some View {
        HStack(spacing: 8) {
            Text("E se eu gastar hoje").font(.body(14, .semibold)).foregroundStyle(Tone.onDark).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(tests, id: \.amount) { t in
                let on = t.amount.cents == spend
                Button { withAnimation(Motion.number) { spend = on ? nil : t.amount.cents } } label: {
                    Text(BRL.rounded(t.amount)).font(.body(15, .bold)).lineLimit(1).fixedSize()
                        .foregroundStyle(on ? Tone.ink : .white)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(on ? .white : Tone.darkTile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: spend)
    }
}

// MARK: - Ritmo

struct WhiteCard<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Cada categoria contra o combinado. O risco marca onde seria hoje.
struct RhythmCard: View {
    @Environment(Router.self) private var router
    var rhythm: Rhythm
    @State private var all = false

    var body: some View {
        let good = rhythm.tone == "bom"
        VStack(alignment: .leading, spacing: 14) {
            Text("\(rhythm.text) Você está \(Text(rhythm.strong).font(.body(15, .bold)).foregroundStyle(good ? Tone.green : Tone.red)) do esperado pra esta altura do mês.")
                .font(.body(15)).foregroundStyle(Tone.soft).lineSpacing(3)
            WhiteCard(padding: 16) {
                ForEach(all ? rhythm.lines : Array(rhythm.lines.prefix(4))) { line($0) }
                HStack {
                    if rhythm.lines.count > 4 {
                        Button(all ? "Ver menos" : "Ver todas") { withAnimation(Motion.card) { all.toggle() } }
                            .font(.body(15, .bold)).foregroundStyle(Tone.green).frame(minHeight: 44)
                    }
                    Spacer()
                    Text("O risco marca onde seria hoje").font(.body(13)).foregroundStyle(Tone.muted)
                }
            }
        }
        .monospacedDigit()
    }

    private func line(_ l: Rhythm.Line) -> some View {
        Button { router.show(.categoria(l.category)) } label: {
            VStack(spacing: 7) {
                HStack {
                    Text(l.name).font(.body(15, .semibold)).foregroundStyle(Tone.ink)
                    Spacer()
                    Text(BRL.rounded(l.spent) + (l.limit.cents > 0 ? " de \(BRL.rounded(l.limit))" : "")).font(.body(15)).foregroundStyle(l.over ? Tone.red : Tone.ink)
                }
                Meter(progress: l.limit.cents > 0 ? Double(l.spent.cents) / Double(l.limit.cents) : 1, color: l.over ? Tone.red : Tone.petrol, height: 10)
                    .overlay {
                        if l.limit.cents > 0 {
                            GeometryReader { g in Rectangle().fill(Tone.ink).frame(width: 2, height: 18).offset(x: g.size.width * rhythm.elapsed, y: -4) }
                        }
                    }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Mostra os lançamentos")
    }
}

// MARK: - Semana

struct WeekCard: View {
    var days: [WeekDay]
    @State private var picked: String?

    private var on: WeekDay { days.first { $0.id == picked } ?? days.first { !$0.items.isEmpty } ?? days[0] }

    var body: some View {
        WhiteCard(padding: 10) {
            HStack(spacing: 2) { ForEach(days) { column($0) } }
            VStack(spacing: 0) {
                ForEach(on.items) { x in
                    HStack {
                        Text(x.name).font(.body(15, .semibold)).foregroundStyle(Tone.ink)
                        Spacer(minLength: 8)
                        Text(price(x)).font(.body(15)).foregroundStyle(x.kind == "entrada" ? Tone.green : Tone.ink)
                    }
                    .padding(.vertical, 5)
                    .accessibilityElement(children: .combine)
                }
                if on.items.isEmpty {
                    Text("Nada marcado pra esse dia.").font(.body(15)).foregroundStyle(Tone.soft).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 4)
        }
        .monospacedDigit()
        .sensoryFeedback(.selection, trigger: picked)
    }

    private func price(_ x: WeekDay.Item) -> String {
        guard let m = x.amount else { return "em dólar" }
        return (m.cents > 0 ? "+ " : "") + BRL.rounded(m.magnitude)
    }

    private func column(_ d: WeekDay) -> some View {
        let picked = d.id == on.id, many = d.items.count > 3
        return Button { withAnimation(Motion.quick) { self.picked = d.id } } label: {
            VStack(spacing: 2) {
                Text(d.label).font(.body(13)).foregroundStyle(Tone.muted)
                Text("\(d.number)").font(.display(18)).foregroundStyle(Tone.ink).padding(.bottom, 4)
                ForEach(d.items.prefix(many ? 2 : 3)) { dot($0) }
                if many { Text("+\(d.items.count - 2)").font(.body(12, .bold)).foregroundStyle(Tone.muted) }
                Spacer(minLength: 0)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.top, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 116)
            .background(picked ? Tone.tile : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(d.day.full): \(d.items.isEmpty ? "nada marcado" : d.items.map(\.name).joined(separator: ", "))")
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }

    private func dot(_ x: WeekDay.Item) -> some View {
        let income = x.kind == "entrada"
        return Group {
            if let letter = x.letter { Text(letter).font(.system(size: 12, weight: .bold)).foregroundStyle(Color(css: x.ink)) } else {
                Image(systemName: income ? "arrow.down" : Cat(rawValue: x.icon ?? "")?.symbol ?? "doc.text").font(.system(size: 10, weight: .semibold)).foregroundStyle(income ? .white : Tone.ink)
            }
        }
        .frame(width: 22, height: 18)
        .background(x.letter != nil ? Color(css: x.color) : income ? Tone.petrol : Tone.track, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

// MARK: - Assinaturas e atalhos

/// O quadradinho de uma assinatura: a letra na cor do serviço.
struct ServiceMark: View {
    var service: Subscriptions.Service
    var size: CGFloat = 42
    var text: String?
    var body: some View {
        Text(text ?? service.letter).font(.custom("RedHatDisplay-ExtraBold", fixedSize: size * 0.45)).foregroundStyle(Color(css: service.ink))
            .frame(width: size, height: size)
            .background(Color(css: service.color), in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct SubscriptionsCard: View {
    var subs: Subscriptions?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Assinaturas").font(.display(22)).foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).accessibilityHidden(true)
                }
                sentence.font(.body(15)).foregroundStyle(Tone.onDark).lineSpacing(3)
                if let subs, !subs.next.isEmpty {
                    HStack(spacing: -6) {
                        ForEach(subs.next.prefix(7).compactMap { subs[$0] }) { s in
                            ServiceMark(service: s, size: 38).padding(2).background(Tone.petrol, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .monospacedDigit()
            .multilineTextAlignment(.leading)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tone.petrol, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.press)
    }

    private var sentence: Text {
        guard let subs else { return Text("Veja num calendário tudo o que cobra sozinho todo mês.") }
        let next = subs.nextText ?? ""
        guard subs.left.cents > 0 else { return Text("Nada mais sai em \(subs.leftName). \(next)") }
        return Text("Ainda saem \(Text(BRL.rounded(subs.left)).font(.body(15, .bold)).foregroundStyle(.white)) em \(subs.leftName). \(next)")
    }
}

struct ShortcutTile: View {
    var title: String
    var symbol: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol).font(.system(size: 20, weight: .medium)).accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(title).font(.body(15, .bold)).multilineTextAlignment(.leading)
            }
            .foregroundStyle(Tone.ink)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 88, maxHeight: .infinity, alignment: .leading)
            .background(Tone.tile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.press)
    }
}
