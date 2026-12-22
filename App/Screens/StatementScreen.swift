import LastroKit
import SwiftUI

struct StatementScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.openSheet) private var openSheet
    @State private var search = ""

    private var e: Engine { store.engine }
    private var cycle: Cycle { e.cycles.first { $0.key == router.statementCycle } ?? e.current }

    private static let fixed: Set<Cat> = [.casa, .familia, .dividas, .parcelas, .igreja, .saude, .fatura]

    private var filters: [(StatementFilter, String)] {
        var f: [(StatementFilter, String)] = [(.tudo, "Tudo"), (.diaADia, "Dia a dia"), (.contas, "Contas")]
        if store.data.partner != nil { f.append((.categoria(.parceiro), store.partnerName)) }
        f.append((.entradas, "Entradas"))
        if case .categoria(let c) = router.filter, c != .parceiro { f.insert((router.filter, store.name(c)), at: 0) }
        return f
    }

    private func matches(_ t: Tx) -> Bool {
        switch router.filter {
        case .tudo: true
        case .diaADia: t.category.isFlexible
        case .contas: Self.fixed.contains(t.category) || t.billId != nil
        case .entradas: t.category == .renda
        case .categoria(let c): t.category == c
        }
    }

    var body: some View {
        let q = Norm.key(search)
        let list = e.transactions(in: cycle).filter { t in
            matches(t) && (q.isEmpty || Norm.key("\(t.title) \(store.name(t.category)) \(t.raw)").contains(q))
        }
        let days = Dictionary(grouping: list, by: \.day).sorted { $0.key > $1.key }
        let out = list.filter { $0.counts && $0.category != .renda }.sum(\.spent)

        List {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(filters, id: \.0) { f in
                            Chip(title: f.1, on: f.0 == router.filter) { withAnimation(Motion.quick) { router.filter = f.0 } }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
                Text("\(list.count) lançamentos em \(cycle.name). Saíram \(BRL.format(out))")
                    .font(.body(14)).monospacedDigit().foregroundStyle(Tone.muted).padding(.horizontal, 20)
                    .contentTransition(.numericText())
            }
            .plainRow(insets: EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))

            if list.isEmpty {
                Text(store.data.transactions.isEmpty ? "Quando o banco estiver ligado, seus gastos aparecem aqui." : "Nada aqui neste mês. Tente outro nome ou volte pra Tudo.")
                    .font(.body(16)).foregroundStyle(Tone.soft).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.vertical, 48)
                    .plainRow()
            }

            ForEach(days, id: \.key) { day, items in
                Section {
                    ForEach(items) { t in row(t) }
                } header: {
                    HStack {
                        Text(label(day)).font(.body(15, .bold)).foregroundStyle(Tone.ink)
                        Spacer()
                        let s = items.filter { $0.counts && $0.category != .renda }.sum(\.spent)
                        if s.cents > 0 { Text(BRL.format(s)).font(.body(15)).monospacedDigit().foregroundStyle(Tone.muted) }
                    }
                    .textCase(nil)
                    .padding(.vertical, 6)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Tone.ground)
        .refreshable { await store.sync(manual: true) }
        .searchable(text: $search, prompt: "Buscar loja, categoria ou banco")
        .navigationTitle("Extrato")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("Mês", selection: Binding(get: { cycle.key }, set: { router.statementCycle = $0 })) {
                        ForEach(e.withData.reversed()) { c in Text(c.title).tag(c.key) }
                    }
                } label: { Text(cycle.title).font(.body(15, .semibold)) }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Recebi", systemImage: "banknote") { openSheet(.recebi) }
                    Button("Gasto em dinheiro", systemImage: "cart") { openSheet(.dinheiro) }
                } label: { Label("Anotar", systemImage: "plus") }
            }
        }
    }

    private func label(_ d: Day) -> String {
        if d == e.today { return "Hoje" }
        if d == e.today.adding(days: -1) { return "Ontem" }
        return d.weekdayName.prefix(1).uppercased() + d.weekdayName.dropFirst() + ", " + d.long
    }

    private func row(_ t: Tx) -> some View {
        Button { openSheet(.lancamento(t.id)) } label: { TransactionRow(t: t) }
            .buttonStyle(.press)
            .plainRow()
            .swipeActions(edge: .trailing) {
                Button(t.ignored ? "Contar" : "Não contar", systemImage: t.ignored ? "plus.circle" : "minus.circle") {
                    store.change(t.ignored ? "Voltou pra conta" : "Fora da conta") { d in
                        if let i = d.transactions.firstIndex(where: { $0.id == t.id }) { d.transactions[i].ignored.toggle() }
                    }
                }
                .tint(Tone.petrol)
            }
    }
}

extension View {
    fileprivate func plainRow(insets: EdgeInsets = EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)) -> some View {
        listRowInsets(insets).listRowBackground(Tone.ground).listRowSeparator(.hidden)
    }
}

struct TransactionRow: View {
    @Environment(AppStore.self) private var store
    var t: Tx

    private var sub: String {
        if t.refundPairId != nil { return t.isOut ? "Estornada, não conta" : "Estorno, não conta" }
        if t.ignored { return "Fora da conta" }
        var parts = [t.category.isNeutral ? t.category.name + ", não conta" : store.name(t.category)]
        if let c = store.card(t.cardId) { parts.append(c.name) }
        if let n = t.installment, let m = t.installments, m > 1 { parts.append("\(n) de \(m)") }
        if t.source == .aviso { parts.append("esperando o banco") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Row {
            IconTile(symbol: t.category.symbol)
                .overlay(alignment: .topTrailing) {
                    if t.question != nil { Circle().fill(Tone.orange).frame(width: 11, height: 11).offset(x: 3, y: -3) }
                }
            TwoLines(title: t.title, sub: sub)
            Amount((t.isOut ? "" : "+ ") + BRL.format(t.amount.magnitude), color: !t.counts ? Color(hex: 0x5E7673) : t.isOut ? Tone.ink : Tone.green)
        }
        .accessibilityElement(children: .combine)
    }
}
