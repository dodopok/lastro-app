import LastroKit
import SwiftUI

struct MonthScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var forward = true

    private var e: Engine { store.engine }
    private var months: [Cycle] { e.withData.suffix(3) + [e.next] }
    private var cycle: Cycle { months.first { $0.key == router.monthCycle } ?? e.current }

    var body: some View {
        let all = months, c = cycle
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Segments(options: all.map(\.title), selected: all.firstIndex(of: c) ?? 0) { i in
                    forward = all[i].start > c.start
                    withAnimation(Motion.card) { router.monthCycle = all[i].key }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)

                Group {
                    if c == e.next { Future(c: c) } else { Past(c: c) }
                }
                .id(c.key)
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))

                Block("Mais do mês") {
                    NavRow(title: "Entradas", sub: "\(BRL.rounded(e.income(in: e.next))) em \(e.next.name)", symbol: "wallet.bifold") { router.go(.entradas) }
                    if store.data.partner != nil {
                        NavRow(title: store.partnerName, sub: "Mesada, faturas e Pix", symbol: "gift") { router.go(.parceiro) }
                    }
                    NavRow(title: "Cartões e dívidas", sub: "\(BRL.rounded(store.data.bills.filter { $0.category == .dividas }.sum { store.engine.amount(of: $0, in: store.engine.next) })) de dívidas em \(store.engine.next.name)", symbol: "creditcard") { router.go(.cartoes) }
                }
            }
            .padding(.bottom, 40)
        }
        .background(Tone.ground)
        .navigationTitle("Mês")
    }

    // MARK: Mês que já começou

    private struct Past: View {
        @Environment(AppStore.self) private var store
        @Environment(Router.self) private var router
        var c: Cycle

        var body: some View {
            let e = store.engine, now = c == e.current
            let end = e.balances(in: c)
            let day = e.flexSpent(in: c)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    if let f = store.data.forecasts[c.key] { figure("A previsão era sobrar", f, Tone.muted) }
                    figure(now ? "Na conta, hoje" : "Na conta, em \(c.end.long)", end.last ?? .zero, Tone.ink)
                }
                Text(sentence(e, day)).font(.body(16)).foregroundStyle(Tone.ink).lineSpacing(3).padding(.top, 14)
                HStack(spacing: 10) {
                    Fact(name: "Entrou", value: BRL.rounded(e.received(in: c)))
                    Fact(name: "Dia a dia", value: BRL.rounded(day))
                    Fact(name: "Parcelas", value: BRL.rounded(e.spent(.parcelas, in: c)))
                }
                .padding(.top, 18)
            }
            .monospacedDigit()
            .padding(.horizontal, 20)
            .padding(.top, 24)

            if now, let p = store.data.plans[c.key], !p.extras.filter({ $0.amount.cents > 0 }).isEmpty || p.reserve.cents + p.debts.cents > 0 {
                PlanTicks(c: c, plan: p)
            }

            Block("Dia a dia") {
                let lines = e.lines(in: c)
                ForEach(lines) { l in CategoryRow(line: l) { router.show(.categoria(l.category), cycle: c.key) } }
                if lines.isEmpty { Text("Nenhum gasto neste mês.").font(.body(16)).foregroundStyle(Tone.soft) }
            }
        }

        private func figure(_ t: String, _ m: Money, _ color: Color) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(t).font(.body(14, .semibold)).foregroundStyle(Tone.soft)
                Text(BRL.format(m)).font(.display(25)).tracking(-0.7).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }

        private func sentence(_ e: Engine, _ day: Money) -> String {
            guard e.withData.count > 1 else { return "O dia a dia levou \(BRL.rounded(day))." }
            let diff = day - e.flexAverage
            if abs(diff.cents) < 10_000 { return "O dia a dia levou \(BRL.rounded(day)), quase igual à sua média." }
            return "O dia a dia levou \(BRL.rounded(day)), \(BRL.rounded(diff.magnitude)) \(diff.isNegative ? "abaixo" : "acima") da sua média."
        }
    }

    /// O que o plano separou e já dá para tirar da frente.
    private struct PlanTicks: View {
        @Environment(AppStore.self) private var store
        var c: Cycle
        var plan: MonthPlan

        var body: some View {
            Block("Separado neste mês", note: "Enquanto não estiver marcado, eu seguro esse dinheiro e ele não entra no \"pode gastar hoje\".") {
                ForEach(plan.extras.filter { $0.amount.cents > 0 }) { x in
                    tick(x.name, x.amount, x.paid) { p in if let i = p.extras.firstIndex(where: { $0.id == x.id }) { p.extras[i].paid.toggle() } }
                }
                if plan.reserve.cents > 0 { tick("Reserva", plan.reserve, plan.reserveMoved) { $0.reserveMoved.toggle() } }
                if plan.debts.cents > 0 { tick("Adiantar dívidas", plan.debts, plan.debtsMoved) { $0.debtsMoved.toggle() } }
            }
        }

        private func tick(_ name: String, _ m: Money, _ on: Bool, _ flip: @escaping (inout MonthPlan) -> Void) -> some View {
            Button {
                store.change(on ? "\(name) voltou a ficar separado" : "\(name): feito") { d in
                    var p = d.plans[c.key] ?? plan
                    flip(&p)
                    d.plans[c.key] = p
                }
            } label: {
                Row(minHeight: 56) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 24)).foregroundStyle(on ? Tone.petrol : Tone.field)
                        .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: on)
                    Text(name).font(.body(16, .semibold)).foregroundStyle(Tone.ink)
                    Spacer()
                    Amount(BRL.format(m), color: on ? Tone.muted : Tone.ink)
                }
            }
            .buttonStyle(.press)
        }
    }

    // MARK: Mês que vem

    private struct Future: View {
        @Environment(AppStore.self) private var store
        @Environment(Router.self) private var router
        @Environment(\.zoom) private var zoom
        var c: Cycle

        var body: some View {
            let e = store.engine, f = e.forecast(c), p = store.data.plans[c.key]
            let free = f.left - (p?.reserve ?? .zero) - (p?.debts ?? .zero)
            VStack(alignment: .leading, spacing: 0) {
                Text("Sobra prevista em \(c.name)").font(.body(16, .semibold)).foregroundStyle(Tone.soft)
                HeroMoney(value: f.left, size: 48, ink: f.left.isNegative ? Tone.red : Tone.ink, faded: Tone.muted).padding(.top, 2)
                Text(e.nextMonthsText).font(.body(15)).foregroundStyle(Tone.soft).lineSpacing(3).padding(.top, 8)
                Button(p?.done == true ? "Mudar o plano" : "Preparar \(c.name)") { router.cover = .preparar }
                    .buttonStyle(.big(p?.done == true ? .quiet : .orange))
                    .zoomSource("preparar", in: zoom)
                    .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            Block(top: 28) {
                PairRow("Entra", BRL.format(f.income))
                PairRow("Contas", BRL.format(f.bills))
                PairRow("Só de \(c.name)", BRL.format(f.extras))
                PairRow(e.limitsTotal.cents > 0 ? "Dia a dia, pelos limites" : "Dia a dia, pela média", BRL.format(f.limits))
                PairRow("Reserva", BRL.format(p?.reserve ?? .zero))
                PairRow("Adiantar dívidas", BRL.format(p?.debts ?? .zero))
                PairRow("Sem destino", BRL.format(free))
            }
            Block("Limites", link: "Mudar", action: { router.go(.limites) }) {
                ForEach(Cat.flexible) { k in PairRow(k.name, BRL.rounded(store.data.limit(k))) }
            }
        }
    }
}

extension Engine {
    /// Uma frase sobre o mês depois do próximo, que não tem os extras.
    var nextMonthsText: String {
        let after = cycle(2), left = forecast(after).left
        return left.isNegative ? "Em \(after.name) faltariam \(BRL.rounded(-left)). Guarde a sobra ou corte mais no dia a dia."
            : "Em \(after.name), no mesmo plano, sobram \(BRL.rounded(left))."
    }
}
