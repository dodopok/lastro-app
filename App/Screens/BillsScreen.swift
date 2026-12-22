import LastroKit
import SwiftUI

struct BillsScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.openSheet) private var openSheet
    /// Vazio escolhe sozinho: o mês atual enquanto houver conta aberta.
    @State private var showNext: Bool?

    private var e: Engine { store.engine }
    private var isNext: Bool { showNext ?? (e.carried == nil && e.open(in: e.current).isEmpty) }
    private var cycle: Cycle { isNext ? e.next : e.current }

    var body: some View {
        let c = cycle
        let open = isNext ? e.bills(in: c).filter { $0.marks[c.key] != .skipped } : e.open(in: c)
        let old = isNext ? nil : e.carried
        let count = open.count + (old?.bills.count ?? 0)
        let total = open.sum { e.amount(of: $0, in: c) } + (old?.bills.sum { e.amount(of: $0, in: old!.cycle) } ?? .zero)
        let done = isNext ? [] : e.bills(in: c).filter { e.state(of: $0, in: c) != .open }

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(count == 0 ? (store.data.bills.isEmpty ? "Nenhuma conta ainda" : "Tudo pago em \(c.name)")
                         : "\(count == 1 ? "1 conta" : "\(count) contas"), \(BRL.rounded(total))")
                        .font(.display(22, bold: true)).foregroundStyle(.white).contentTransition(.numericText())
                    Text(isNext ? "Cada salário paga um grupo de contas. Pra trocar, toque na conta." : "Marque o que já pagou. O banco confirma sozinho depois.")
                        .font(.body(15)).foregroundStyle(Tone.onDark)
                    Segments(options: [e.current.title, e.next.title], selected: isNext ? 1 : 0, dark: true) { i in
                        withAnimation(Motion.card) { showNext = i == 1 }
                    }
                    .padding(.top, 12)
                    if !isNext, !e.payNow.isEmpty {
                        Button { router.go(.pagar) } label: { Label("Pagar uma por uma", systemImage: "doc.on.doc") }.buttonStyle(.big(.white, height: 50)).padding(.top, 12)
                    }
                }
                .monospacedDigit()
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .bottom) { Tone.petrol.frame(height: 1400) }

                if let old {
                    Block("Ficou de \(old.cycle.name)", note: "O salário virou o mês antes de você pagar.") { ForEach(old.bills) { row($0, old.cycle) } }
                }
                ForEach(store.data.incomes.sorted { e.payday(of: $0, in: c) < e.payday(of: $1, in: c) }) { i in group(i, open.filter { e.payer(of: $0, in: c)?.id == i.id }, c) }
                group(nil, open.filter { e.payer(of: $0, in: c) == nil }, c)

                if !done.isEmpty {
                    Block("Já resolvidas") { ForEach(done) { row($0, c) } }
                }
                Block(top: 16) {
                    NavRow(title: "Pagar as contas", sub: "Guarde o Pix de cada uma e só copie no dia", symbol: "doc.on.doc") { router.go(.pagar) }
                    AddRow(title: "Outra conta") { openSheet(.conta(nil)) }
                }
            }
            .padding(.bottom, 40)
        }
        .background(Tone.ground)
        .navigationTitle("Contas")
        .toolbarBackground(Tone.petrol, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Nova conta", systemImage: "plus") { openSheet(.conta(nil)) } }
        }
    }

    @ViewBuilder
    private func group(_ i: Income?, _ bills: [Bill], _ c: Cycle) -> some View {
        if !bills.isEmpty {
            let total = bills.sum { e.amount(of: $0, in: c) }
            Block {
                let count = "\(bills.count == 1 ? "1 conta" : "\(bills.count) contas"), \(BRL.format(total)) no total. "
                Text(i.map { payWith($0.name) } ?? "Sem salário escolhido").font(.display(20)).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
                if let i {
                    let left = e.amount(of: i, in: c) - total
                    Text(count + subtitle(i, c, left)).font(.body(14)).foregroundStyle(left.isNegative && isNext ? Tone.red : Tone.soft).padding(.top, 2).padding(.bottom, 12)
                } else {
                    Text(count + "Toque numa conta pra dizer qual salário paga.").font(.body(14)).foregroundStyle(Tone.soft).padding(.top, 2).padding(.bottom, 12)
                }
                ForEach(bills) { row($0, c) }
            }
            .transition(.opacity)
        }
    }

    private func subtitle(_ i: Income, _ c: Cycle, _ left: Money) -> String {
        let day = e.payday(of: i, in: c)
        guard isNext else { return e.received(i, in: c).cents > 0 ? "O dinheiro já caiu." : "O dinheiro cai em \(day.long)." }
        return "Caem \(BRL.rounded(e.amount(of: i, in: c))) em \(day.long) e " + (left.isNegative ? "faltam \(BRL.rounded(-left))." : "sobram \(BRL.rounded(left)).")
    }

    /// Deixa claro que o grupo é de contas, e não o valor do salário.
    private func payWith(_ name: String) -> String {
        name.hasPrefix("Salário") ? "Pagar com o s" + name.dropFirst() : "Pagar com " + name
    }

    private func row(_ b: Bill, _ c: Cycle) -> some View {
        let state = e.state(of: b, in: c)
        return HStack(spacing: 0) {
            Button { openSheet(.conta(b.id)) } label: {
                Row {
                    IconTile(symbol: b.cardId == nil ? b.category.symbol : "creditcard")
                    TwoLines(title: b.name, sub: sub(b, state, c))
                    Amount(amount(b, state, c), color: state == .open ? Tone.ink : Tone.muted)
                }
            }
            .buttonStyle(.press)
            if !isNext { PayCheck(paid: state != .open, locked: isBankPaid(state)) { toggle(b, state, c) }.accessibilityLabel(state == .open ? "Marcar \(b.name) como paga" : "Reabrir \(b.name)") }
        }
        .accessibilityElement(children: .contain)
    }

    private func isBankPaid(_ s: Engine.BillState) -> Bool {
        if case .paid(_, let day) = s { return day != nil }
        return false
    }

    private func amount(_ b: Bill, _ s: Engine.BillState, _ c: Cycle) -> String {
        if case .paid(let m, _) = s { return BRL.format(m) }
        return BRL.format(e.amount(of: b, in: c))
    }

    private func sub(_ b: Bill, _ s: Engine.BillState, _ c: Cycle) -> String {
        switch s {
        case .paid(_, let day?): return "Paga em \(day.long)"
        case .paid(_, nil): return "Você marcou como paga"
        case .skipped: return "Pulada neste mês"
        case .open:
            if b.hasItems {
                let due = (b.items ?? []).filter { $0.number(in: c.key) != nil }
                return due.count == 1 ? due[0].title : "\(due.count) compras neste mês"
            }
            if let n = b.note { return n }
            guard let (m, when) = e.lastPaid(b) else { return "Ainda não apareceu no banco" }
            return "Em \(when.name): \(BRL.format(m))"
        }
    }

    private func toggle(_ b: Bill, _ s: Engine.BillState, _ c: Cycle) {
        store.change(s == .open ? "\(b.name): paga" : "\(b.name) voltou pra lista") { d in
            guard let i = d.bills.firstIndex(where: { $0.id == b.id }) else { return }
            d.bills[i].marks[c.key] = s == .open ? .paid : nil
        }
    }
}

/// Bolinha de marcar, com um pulo quando vira paga.
private struct PayCheck: View {
    var paid: Bool
    var locked: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: paid ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 24))
                .foregroundStyle(paid ? Tone.petrol : Tone.field)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: paid)
                .frame(width: 44, height: 44)
        }
        .padding(.trailing, -10)
        .disabled(locked)
        .sensoryFeedback(.success, trigger: paid) { $1 }
    }
}

/// Escolha entre poucos, com o fundo que desliza.
struct Segments: View {
    var options: [String]
    var selected: Int
    var dark = false
    var pick: (Int) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                Button { pick(i) } label: {
                    Text(options[i]).font(.body(14, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(i == selected ? (dark ? Tone.ink : .white) : (dark ? .white : Tone.ink))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .padding(.horizontal, 4)
                        .background {
                            if i == selected {
                                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(dark ? .white : Tone.petrol).matchedGeometryEffect(id: "on", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(i == selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(dark ? Tone.darkTile : Tone.tile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(Motion.card, value: selected)
        .sensoryFeedback(.selection, trigger: selected)
    }
}
