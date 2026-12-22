import Charts
import LastroKit
import SwiftUI

// MARK: - Entradas

struct IncomesScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSheet) private var openSheet

    var body: some View {
        let e = store.engine
        Page("Entradas") {
            Lead("O que está ligado conta no plano de \(e.next.name). Mudou o salário ou o emprego? Toque na entrada.")
            Button("Recebi") { openSheet(.recebi) }.buttonStyle(.big()).padding(.horizontal, 20).padding(.top, 20)
            ForEach(store.data.incomes) { i in
                if let now = e.drift(of: i) { drift(i, now) }
            }
            VStack(alignment: .leading, spacing: 0) { IncomeList(cycle: e.next) }.padding(.horizontal, 20).padding(.top, 20)
            Block("O que o banco mostrou", note: "Últimos recebimentos de cada uma.") {
                ForEach(store.data.incomes) { i in
                    let h = store.data.transactions.filter { $0.incomeId == i.id && !$0.ignored }.prefix(3).reversed().map { BRL.rounded($0.amount) }
                    Row(minHeight: 60) { TwoLines(title: i.name, sub: h.isEmpty ? "Ainda não apareceu" : h.joined(separator: ", ")) }
                }
            }
            if !e.unclaimed.isEmpty {
                Block("Chegou mais de uma vez", note: "Se é uma renda sua, eu passo a reconhecer. Se é empréstimo ou devolução, deixe como está.") {
                    ForEach(e.unclaimed.prefix(5)) { sender($0) }
                }
            }
        }
    }

    /// O banco mostrou outro valor duas vezes seguidas.
    private func drift(_ i: Income, _ now: Money) -> some View {
        let next = store.engine.next
        return Block(top: 16) {
            Tip("**\(i.name)** está em \(BRL.format(i.amount(at: next.key))), mas os dois últimos vieram diferentes. O mais recente foi **\(BRL.format(now))**.") {
                Button("Usar \(BRL.format(now))") {
                    store.change("\(i.name): \(BRL.format(now)) a partir de \(next.name)") { d in
                        guard let k = d.incomes.firstIndex(where: { $0.id == i.id }) else { return }
                        d.incomes[k].changes = (d.incomes[k].changes ?? [:]).merging([next.key: now]) { $1 }
                    }
                }
                .buttonStyle(.big(.quiet, height: 50))
            }
        }
    }

    private func sender(_ s: Engine.Sender) -> some View {
        let pattern = s.pattern.replacingOccurrences(of: "TRANSFERENCIA RECEBIDA - ", with: ""), name = Norm.title(pattern)
        let last = s.list.map(\.day).max() ?? store.engine.today
        return Button {
            var i = Income(name: name, amount: .zero, rule: .day(last.day), matchers: [pattern], tolerance: 0)
            i.variable = true
            openSheet(.novaEntrada(i))
        } label: {
            Row { TwoLines(title: name, sub: "\(s.list.count) vezes, a última em \(last.long)"); Amount(BRL.format(s.total)) }
        }
        .buttonStyle(.press)
    }
}

// MARK: - Par

struct PartnerScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSheet) private var openSheet

    var body: some View {
        let e = store.engine, c = e.current
        let pix = e.partnerPix(in: c), sent = pix.filter(\.isOut), back = pix.filter { !$0.isOut }.sum(\.amount)
        let allowance = store.data.bills.first { $0.id == store.data.partner?.allowanceBillId }
        let blank = sent.filter { $0.label == nil && $0.billId == nil }.sum(\.spent)
        let older = unlabeled(e)
        Page(store.partnerName) {
            Lead("\(sent.count) Pix desde \(c.start.long). Separo mesada, faturas e casa pra você não misturar.")
            HStack(spacing: 10) {
                Fact(name: "Você mandou", value: BRL.rounded(sent.sum(\.spent)))
                Fact(name: "Voltou", value: BRL.rounded(back))
                Fact(name: "Diferença", value: BRL.rounded(sent.sum(\.spent) - back))
            }
            .padding(.horizontal, 20).padding(.top, 22)
            Block(top: 20) {
                Row(minHeight: 60) {
                    TwoLines(title: "Mesada", sub: "Combinado: \(BRL.rounded(allowance?.amount ?? .zero))")
                    Amount(BRL.format(e.partnerSent(.mesada, in: c)))
                }
                ForEach(store.data.cards) { k in
                    Row(minHeight: 60) {
                        TwoLines(title: "Fatura \(k.name)", sub: store.data.bills.first { $0.cardId == k.id }.map { "Previsto: \(BRL.rounded($0.amount))" } ?? "Sem valor previsto")
                        Amount(BRL.format(e.partnerSent(.fatura(cardId: k.id), in: c)))
                    }
                }
                Row(minHeight: 60) {
                    TwoLines(title: "Casa", sub: "Gastos dos dois")
                    Amount(BRL.format(e.partnerSent(.casa, in: c)))
                }
                if blank.cents > 0 {
                    Row(minHeight: 60) {
                        TwoLines(title: "Sem rótulo", sub: "Toque abaixo pra dizer o que era", subColor: Tone.orangeText)
                        Amount(BRL.format(blank))
                    }
                }
            }
            Block("Mesada") {
                if let a = allowance {
                    NavRow(title: "Valor da mesada", sub: "\(BRL.rounded(a.amount)) com \(store.income(a.incomeId)?.name ?? "nenhum salário")", symbol: "gift") { openSheet(.conta(a.id)) }
                }
                SwitchRow(title: "Descontar o que passar", sub: "Mesada de \(e.next.name): \(BRL.rounded(allowance.map { e.amount(of: $0, in: e.next) } ?? .zero))",
                          on: Binding(get: { store.data.partner?.discountOverflow ?? false }, set: { v in store.change { $0.partner?.discountOverflow = v } }))
                NavRow(title: "Nome e como aparece no banco", sub: store.data.partner?.matchers.joined(separator: ", ") ?? "", symbol: "person") { openSheet(.parceiro) }
            }
            if !sent.isEmpty {
                Block("Pix do mês") {
                    ForEach(sent.sorted { $0.amount < $1.amount }.prefix(12)) { t in PixLabelRow(t: t) }
                }
            }
            if !older.isEmpty {
                Block("Meses anteriores, sem rótulo", note: "Os maiores. Dizer o que foi deixa a média certa.") {
                    ForEach(older) { t in PixLabelRow(t: t) }
                }
            }
        }
    }

    /// Os dois meses anteriores também contam na média, então dá para rotular os maiores.
    private func unlabeled(_ e: Engine) -> [Tx] {
        let past = e.withData.filter { $0 != e.current }.suffix(2)
        let all: [Tx] = past.flatMap { e.partnerPix(in: $0) }
        let blank = all.filter { $0.isOut && $0.label == nil && $0.billId == nil && $0.spent.cents >= 10_000 }
        return Array(blank.sorted { $0.amount < $1.amount }.prefix(12))
    }
}

private struct PixLabelRow: View {
    @Environment(AppStore.self) private var store
    var t: Tx

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Amount(BRL.format(t.spent))
                Spacer()
                Text(t.day.long).font(.body(14)).foregroundStyle(Tone.muted)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    chip("Mesada", .mesada)
                    ForEach(store.data.cards) { c in chip(c.name, .fatura(cardId: c.id)) }
                    chip("Casa", .casa)
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Rectangle().fill(Tone.line).frame(height: 1) }
    }

    private func chip(_ name: String, _ l: PixLabel) -> some View {
        Chip(title: name, on: t.label == l) {
            if t.label == l {
                store.change { d in
                    guard let i = d.transactions.firstIndex(where: { $0.id == t.id }) else { return }
                    d.transactions[i].label = nil
                    d.transactions[i].billId = nil
                    d.transactions[i].category = .parceiro
                }
            } else {
                store.change(action: .answer(.init(id: t.id, label: l))) { d in d.preview(t.id) { $0.label = l } }
            }
        }
    }
}

// MARK: - Cartões e dívidas

struct CardsScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.openSheet) private var openSheet

    var body: some View {
        let e = store.engine, d = store.data
        let installments = Dictionary(grouping: e.transactions(in: e.current).filter { $0.category == .parcelas && $0.counts }, by: \.title)
            .map { ($0.key, $0.value.sum(\.spent)) }.sorted { $0.1 > $1.1 }
        let debts = d.bills.filter { $0.category == .dividas && $0.cardId == nil }
        Page("Cartões e dívidas") {
            Block("Cartões", top: 12) {
                ForEach(d.cards) { c in
                    NavRow(title: c.name, sub: cardSub(c), symbol: "creditcard") { router.go(.cartao(c.id)) }
                }
                AddRow(title: "Outro cartão") { openSheet(.cartao(nil)) }
            }
            Block(top: 20) {
                Tip("Pagar a fatura **não conta como gasto**. O gasto é cada compra do cartão, então nada entra duas vezes.")
            }
            Block("Parcelas no Pix e boleto", note: installments.isEmpty ? "Nenhuma neste mês." : "Levam \(BRL.rounded(e.average(.parcelas))) por mês, em média.", top: 14) {
                ForEach(installments, id: \.0) { PairRow($0.0, BRL.format($0.1)) }
            }
            Block("Dívidas", note: debts.isEmpty ? "Nenhuma conta marcada como dívida." : "\(BRL.rounded(debts.sum { e.amount(of: $0, in: e.next) })) em \(e.next.name).") {
                ForEach(debts) { b in
                    Button { router.go(.divida(b.id)) } label: {
                        Row { TwoLines(title: b.name, sub: debtSub(b)); Amount(BRL.format(e.amount(of: b, in: e.next))) }
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    private func cardSub(_ c: Card) -> String {
        if let i = store.engine.invoice(of: c), !i.purchases.isEmpty { return "Fatura aberta: \(BRL.rounded(i.total)), fecha dia \(i.closes.day)" }
        if let b = store.data.bills.first(where: { $0.cardId == c.id }) { return "\(BRL.rounded(b.amount)) previstos em \(store.engine.next.name)" }
        return c.accountId == nil ? "Ainda não está ligado" : "Sem compras nesta fatura"
    }

    private func debtSub(_ b: Bill) -> String {
        if b.hasItems {
            let t = store.engine.tab(of: b)
            return t.end.map { "Faltam \(BRL.rounded(t.left)), até \(MonthKey.name($0)) de \(MonthKey.year($0))" } ?? "Nada parcelado em aberto"
        }
        guard let left = b.debtLeft, left.cents > 0, b.amount.cents > 0 else { return "Diga quanto falta pra eu calcular o fim" }
        let n = Int((Double(left.cents) / Double(b.amount.cents)).rounded(.up))
        let end = store.engine.cycle(n)
        return "Faltam \(BRL.rounded(left)), acaba em " + (n == 1 ? "1 mês" : "\(n) meses") + (n <= 14 ? ", \(end.name) de \(end.year)" : "")
    }
}

struct CardScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.openSheet) private var openSheet
    var id: String

    var body: some View {
        if let c = store.card(id) { content(c) } else { Page("Cartão") { Lead("Este cartão foi apagado.") } }
    }

    private func content(_ c: Card) -> some View {
        let e = store.engine
        return Page(c.name) {
            if let inv = e.invoice(of: c) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Fatura aberta").font(.body(16, .semibold)).foregroundStyle(Tone.soft)
                    HeroMoney(value: inv.total, size: 48, ink: Tone.ink, faded: Tone.muted)
                    Text("Fecha dia \(inv.closes.short) e vence dia \(inv.due.short). Compra feita depois do fechamento só pesa na próxima.")
                        .font(.body(15)).foregroundStyle(Tone.soft).lineSpacing(3).padding(.top, 8)
                    if let cap = c.cap, cap.cents > 0 {
                        let p = Double(inv.total.cents) / Double(cap.cents)
                        Meter(progress: p, color: p > 1 ? Tone.red : Tone.petrol, height: 8).padding(.top, 14)
                        Text("\(Int((p * 100).rounded()))% do teto combinado de \(BRL.rounded(cap))").font(.body(14)).foregroundStyle(p > 1 ? Tone.red : Tone.muted).padding(.top, 8)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8)

                Block("Já comprometido", note: "A fatura aberta e as parcelas que ainda vêm.") { chart(c, inv) }

                if !inv.purchases.isEmpty {
                    Block("Quem gastou", note: "Toda compra começa em Casa. Toque se foi só de um.") {
                        HStack(spacing: 10) {
                            ForEach(Spender.allCases, id: \.self) { s in
                                Fact(name: name(s), value: BRL.rounded(inv.purchases.filter { ($0.spender ?? .casa) == s && $0.counts }.sum(\.spent)))
                            }
                        }
                        .padding(.bottom, 14)
                        ForEach(inv.purchases) { purchase($0) }
                    }
                }
            } else {
                Block(top: 12) {
                    Tip("Diga o dia em que a fatura fecha e vence pra eu montar a fatura aberta.") {
                        Button("Completar o cartão") { openSheet(.cartao(c.id)) }.buttonStyle(.big(.quiet, height: 50))
                    }
                }
            }
            Block(top: 24) {
                if c.accountId == nil {
                    Button("Ligar este cartão") { router.go(store.hasKeys ? .bancos : .conectar) }.buttonStyle(.big())
                }
                Button("Editar o cartão") { openSheet(.cartao(c.id)) }.buttonStyle(.big(.plain, height: 48))
            }
        }
    }

    private func name(_ s: Spender) -> String {
        switch s {
        case .casa: "Casa"
        case .eu: "Você"
        case .parceiro: store.data.partner?.name ?? "Outra pessoa"
        }
    }

    private struct Bar: Identifiable { let id: Int; let month: String; let value: Money }

    private func chart(_ c: Card, _ inv: Engine.Invoice) -> some View {
        let bars = store.engine.committed(of: c).enumerated().map { i, m in
            Bar(id: i, month: String(Day(inv.due.year, inv.due.month, 1).adding(months: i).monthName.prefix(3)), value: m)
        }
        return Chart(bars) { b in
            BarMark(x: .value("Mês", b.month), y: .value("Valor", b.value.reais), width: .ratio(0.7))
                .foregroundStyle(Tone.petrol)
                .cornerRadius(6)
                .annotation(position: .top) { Text(BRL.rounded(b.value)).font(.body(13, .semibold)).foregroundStyle(Tone.ink) }
        }
        .chartYAxis(.hidden)
        .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.body(13, .semibold)).foregroundStyle(Tone.muted) } }
        .frame(height: 150)
    }

    private func purchase(_ t: Tx) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { openSheet(.lancamento(t.id)) } label: {
                HStack {
                    TwoLines(title: t.title, sub: t.day.long + ((t.installments ?? 1) > 1 ? ", \(t.installment ?? 1) de \(t.installments ?? 1)" : ""))
                    Amount(BRL.format(t.spent))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            HStack(spacing: 6) {
                ForEach(Spender.allCases, id: \.self) { s in
                    Chip(title: name(s), on: (t.spender ?? .casa) == s, fills: true) {
                        store.change { d in if let i = d.transactions.firstIndex(where: { $0.id == t.id }) { d.transactions[i].spender = s } }
                    }
                }
            }
        }
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Rectangle().fill(Tone.line).frame(height: 1) }
    }
}

// MARK: - Limites

struct LimitsScreen: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let e = store.engine
        Page("Limites") {
            Lead(e.limitsActive ? "Valem agora, em \(e.current.name), e nos próximos meses." : "Valem a partir de \(e.next.start.long), quando \(e.next.name) começa.")
            VStack(alignment: .leading, spacing: 0) { LimitsEditor() }.padding(.horizontal, 20).padding(.top, 20)
            if !e.limitsActive, e.limitsTotal.cents > 0 {
                Block(top: 24) {
                    Button("Começar a valer hoje") { store.change("Limites valendo") { $0.settings.limitsFrom = e.current.start } }.buttonStyle(.big(.quiet, height: 50))
                }
            }
        }
    }
}
