import LastroKit
import SwiftUI

/// Os cinco passos para deixar o próximo mês pronto.
struct PlanScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var step = 0
    @State private var forward = true

    private var e: Engine { store.engine }
    private var c: Cycle { e.next }
    private var plan: MonthPlan { store.data.plans[c.key] ?? MonthPlan() }
    private var left: Money { e.forecast(c).left }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { back() } label: {
                    Image(systemName: step == 0 ? "xmark" : "chevron.left").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44)
                        .contentTransition(.symbolEffect(.replace))
                }
                .foregroundStyle(Tone.ink)
                .accessibilityLabel(step == 0 ? "Fechar" : "Voltar")
                StepBars(count: 5, index: step)
                Text("\(step + 1) de 5").font(.body(14, .semibold)).foregroundStyle(Tone.muted).monospacedDigit().contentTransition(.numericText())
            }
            .padding(.leading, 12)
            .padding(.trailing, 20)

            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        switch step {
                        case 0: income
                        case 1: bills
                        case 2: extras
                        case 3: daily
                        default: leftover
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 32)
                }
                .id(step)
                .transition(still ? .opacity : .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                                          removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .clipped()
        }
        .background(Tone.ground)
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
        .sensoryFeedback(.impact(weight: .light), trigger: step)
    }

    private func back() {
        if step == 0 { dismiss() } else { move(-1) }
    }

    private func move(_ by: Int) {
        forward = by > 0
        withAnimation(Motion.card) { step += by }
    }

    // MARK: Barra de baixo

    private var bar: some View {
        let after = e.cycle(2), then = e.forecast(after).left
        return VStack(spacing: 12) {
            HStack {
                total("Sobra em \(c.name)", left, .leading)
                Spacer()
                total("Em \(after.name)", then, .trailing)
            }
            Button(step == 4 ? "Fechar o plano" : "Continuar") {
                if step < 4 { move(1) } else { finish() }
            }
            .buttonStyle(.big(.white, height: 52))
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background { Tone.petrol.ignoresSafeArea(edges: .bottom) }
    }

    private func total(_ name: String, _ m: Money, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 2) {
            Text(name).font(.body(13)).foregroundStyle(Tone.onDark)
            Text(BRL.rounded(m)).font(.display(22)).monospacedDigit().foregroundStyle(m.isNegative ? Tone.orangeSoft : .white)
                .contentTransition(.numericText(value: Double(m.cents)))
                .animation(Motion.number, value: m)
        }
        .accessibilityElement(children: .combine)
    }

    private func finish() {
        let key = c.key, name = c.title
        store.change("\(name) está pronto") { d in
            var p = d.plans[key] ?? MonthPlan()
            p.done = true
            d.plans[key] = p
        }
        router.showMonth(key)
    }

    private func edit(_ body: @escaping (inout MonthPlan) -> Void) {
        store.change { d in
            var p = d.plans[c.key] ?? MonthPlan()
            body(&p)
            d.plans[c.key] = p
        }
    }

    // MARK: Passos

    @ViewBuilder
    private func head(_ title: String, _ sub: String) -> some View {
        Text(title).font(.display(28)).tracking(-0.5).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
        Text(sub).font(.body(16)).foregroundStyle(Tone.soft).lineSpacing(3).padding(.top, 8).padding(.bottom, 18)
    }

    @ViewBuilder
    private var income: some View {
        head("Quanto entra em \(c.name)?", "O mês começa quando cai o \(store.anchor?.name ?? "salário"), não no dia 1º.")
        IncomeList(cycle: c)
    }

    @ViewBuilder
    private var bills: some View {
        head("As contas estão certas?", "Comparei cada uma com o que saiu do banco.")
        ForEach(changed, id: \.0.id) { b, paid, when in
            Tip("Você combinou \(BRL.format(b.amount)) pra **\(b.name)**, mas saíram **\(BRL.format(paid))** em \(when.name).") {
                Button("Usar \(BRL.format(paid))") {
                    store.change("\(b.name) agora é \(BRL.format(paid))") { d in
                        if let i = d.bills.firstIndex(where: { $0.id == b.id }) { d.bills[i].amount = paid }
                    }
                }
                .buttonStyle(.big(.quiet, height: 50))
            }
            .transition(.scale(scale: 0.95).combined(with: .opacity))
        }
        BillList(cycle: c)
    }

    /// Contas em que o banco mostrou pelo menos 5% e R$ 5 a mais.
    private var changed: [(Bill, Money, Cycle)] {
        store.data.bills.compactMap { b in
            guard b.cardId == nil, b.id != store.data.partner?.allowanceBillId, let (paid, when) = e.lastPaid(b),
                  paid.cents - b.amount.cents >= max(500, b.amount.cents / 20) else { return nil }
            return (b, paid, when)
        }
        .prefix(2).map { $0 }
    }

    private static let ideas: [(String, String, String)] = [
        ("Imposto", "Imposto de renda, INSS ou da empresa", "doc.text"),
        ("IPVA e licenciamento", "Costuma vencer em janeiro e fevereiro", "car"),
        ("Outro gasto do mês", "Matrícula, viagem, presente", "bag"),
    ]

    @ViewBuilder
    private var extras: some View {
        head("Tem gasto só de \(c.name)?", "É o que costuma furar o mês, porque não aparece nas contas de sempre.")
        ForEach(plan.extras.filter { $0.amount.cents == 0 && ($0.suggested?.cents ?? 0) > 0 }) { x in
            if let s = x.suggested {
                Tip("**\(x.name)**: \(x.note ?? "eu sugiro \(BRL.rounded(s))"). Aqui ainda não tem nada.") {
                    Button("Colocar \(BRL.rounded(s))") { set(x.name, s) }.buttonStyle(.big(.quiet, height: 50))
                }
            }
        }
        ForEach(rows, id: \.0) { name, sub, symbol in
            StepperRow(title: name, sub: sub, symbol: symbol,
                       value: Binding(get: { plan.extras.first { $0.name == name }?.amount ?? .zero }, set: { set(name, $0) }), step: Money(reais: 100))
        }
    }

    private var rows: [(String, String, String)] {
        let mine = plan.extras.filter { x in !Self.ideas.contains { $0.0 == x.name } }.map { ($0.name, $0.note ?? "Só neste mês", "bag") }
        let known = Self.ideas.map { i in (i.0, plan.extras.first { $0.name == i.0 }?.note ?? i.1, i.2) }
        return mine + known
    }

    private func set(_ name: String, _ m: Money) {
        edit { p in
            if let i = p.extras.firstIndex(where: { $0.name == name }) { p.extras[i].amount = m } else { p.extras.append(.init(name: name, amount: m)) }
        }
    }

    @ViewBuilder
    private var daily: some View {
        head("Quanto vai pro dia a dia?", e.flexAverage.cents > 0 ? "Nos últimos meses foram \(BRL.rounded(e.flexAverage)) em média." : "Mercado, delivery, transporte e saídas.")
        LimitsEditor()
    }

    @ViewBuilder
    private var leftover: some View {
        let used = plan.reserve + plan.debts
        head("Pra onde vai a sobra?", "Dinheiro sem destino some no dia a dia. Diga antes.")
        Tip(e.nextMonthsText)
        StepperRow(title: "Reserva", sub: "Pra o mês não zerar de novo", symbol: "banknote",
                   value: Binding(get: { plan.reserve }, set: { m in edit { $0.reserve = m } }), step: Money(reais: 250), max: max(.zero, left - plan.debts))
        StepperRow(title: "Adiantar dívidas", sub: "Comece pela menor", symbol: "doc.text",
                   value: Binding(get: { plan.debts }, set: { m in edit { $0.debts = m } }), step: Money(reais: 250), max: max(.zero, left - plan.reserve))
        PairRow("Sem destino", BRL.format(left - used))
    }
}

/// Contas em lista simples, para conferir e editar.
struct BillList: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSheet) private var openSheet
    var cycle: Cycle

    var body: some View {
        ForEach(store.engine.bills(in: cycle)) { b in
            Button { openSheet(.conta(b.id)) } label: {
                Row {
                    TwoLines(title: b.name, sub: sub(b))
                    Amount(BRL.format(store.engine.amount(of: b, in: cycle)))
                }
            }
            .buttonStyle(.press)
        }
        AddRow(title: "Outra conta") { openSheet(.conta(nil)) }
    }

    private func sub(_ b: Bill) -> String {
        if let n = b.note { return n }
        guard let (m, when) = store.engine.lastPaid(b) else { return "Ainda não apareceu no banco" }
        return "Em \(when.name): \(BRL.format(m))"
    }
}

/// Entradas com chave de ligar e o aviso do que vem a mais só neste mês.
struct IncomeList: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSheet) private var openSheet
    var cycle: Cycle

    var body: some View {
        let e = store.engine
        ForEach(store.data.incomes.filter { ($0.extras[cycle.key]?.amount.cents ?? 0) > 0 }) { i in
            if let x = i.extras[cycle.key] {
                Tip("**\(i.name)** vem com **\(BRL.format(x.amount))** a mais desta vez: \(x.reason). \(e.cycle(2).title) volta ao normal, então guarde esse extra.")
            }
        }
        ForEach(store.data.incomes.filter { ($0.until ?? e.current.key) >= e.current.key }) { i in
            HStack(spacing: 12) {
                Button { openSheet(.entrada(i.id)) } label: {
                    HStack {
                        TwoLines(title: i.name, sub: when(i))
                        Amount(amount(i), color: i.enabled ? Tone.ink : Tone.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                Toggle("Contar \(i.name)", isOn: Binding(get: { i.enabled }, set: { on in
                    store.change { d in if let k = d.incomes.firstIndex(where: { $0.id == i.id }) { d.incomes[k].enabled = on } }
                }))
                .labelsHidden()
                .tint(Tone.petrol)
            }
            .frame(minHeight: 68)
            .overlay(alignment: .top) { Rectangle().fill(Tone.line).frame(height: 1) }
        }
        AddRow(title: "Outra entrada") { openSheet(.entrada(nil)) }
    }

    private func amount(_ i: Income) -> String {
        guard i.isActive(cycle.key) else { return (i.until ?? cycle.key) < cycle.key ? "saiu" : "depois" }
        let m = store.engine.amount(of: i, in: cycle)
        return i.varies && m.cents == 0 ? "varia" : BRL.format(m)
    }

    private func when(_ i: Income) -> String {
        guard i.enabled else { return i.note ?? "Não conta no plano" }
        if let u = i.until, u < cycle.key { return "Contou até \(MonthKey.name(u))" }
        if let f = i.from, f > cycle.key { return "Começa em \(MonthKey.name(f))" }
        guard i.varies else { return "Cai em \(store.engine.payday(of: i, in: cycle).long)" + (i.until.map { ", até \(MonthKey.name($0))" } ?? "") }
        guard let last = store.data.transactions.first(where: { $0.incomeId == i.id && !$0.ignored }) else { return "Conta quando cair" }
        return "Conta quando cair. Último: \(BRL.rounded(last.amount)) em \(last.day.long)"
    }
}

struct LimitsEditor: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let e = store.engine, total = e.limitsTotal, days = max(e.next.length, 1)
        if e.flexAverage.cents > 0 {
            HStack(spacing: 8) {
                ForEach([("Como hoje", 1.0), ("Cortar 20%", 0.8), ("Cortar 40%", 0.6)], id: \.0) { name, k in
                    let s = store.suggested(k)
                    Chip(title: name, on: Cat.flexible.allSatisfy { store.data.limit($0) == s[$0.rawValue] }, fills: true) {
                        withAnimation(Motion.number) { store.setLimits { $0 = s } }
                    }
                }
            }
            .padding(.bottom, 14)
        }
        Text("\(BRL.rounded(total)) no mês, \(BRL.rounded((total * 7).divided(by: days))) por semana, \(BRL.format(total.divided(by: days))) por dia")
            .font(.body(16, .semibold)).monospacedDigit().foregroundStyle(Tone.ink).padding(.bottom, 14)
            .contentTransition(.numericText())
        ForEach(Cat.flexible) { c in
            StepperRow(title: c.name, sub: e.average(c).cents > 0 ? "Média: \(BRL.rounded(e.average(c)))" : "Ainda sem média", symbol: c.symbol,
                       value: Binding(get: { store.data.limit(c) }, set: { store.setLimit(c, $0) }), step: Money(reais: 50))
        }
    }
}
