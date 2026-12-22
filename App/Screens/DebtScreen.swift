import Charts
import LastroKit
import SwiftUI

/// O que falta pagar a alguém, compra por compra, e o que já foi mandado.
struct DebtScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSheet) private var openSheet
    var id: String

    var body: some View {
        if let b = store.data.bills.first(where: { $0.id == id }) { content(b) } else { Page("Dívida") { Lead("Esta conta foi apagada.") } }
    }

    private func content(_ b: Bill) -> some View {
        let t = store.engine.tab(of: b)
        let open = t.items.filter { $0.left.cents > 0 || $0.item.count == nil }, done = t.items.filter { $0.left.cents == 0 && $0.item.count != nil }
        return Page(b.name) {
            if b.hasItems {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Falta pagar").font(.body(16, .semibold)).foregroundStyle(Tone.soft)
                    HeroMoney(value: t.left, size: 48, ink: Tone.ink, faded: Tone.muted)
                    Text((t.end.map { "Acaba em \(MonthKey.name($0)) de \(MonthKey.year($0)). " } ?? "") + "Em \(MonthKey.name(t.from)) são \(BRL.format(t.due)).")
                        .font(.body(15)).foregroundStyle(Tone.soft).lineSpacing(3).padding(.top, 8)
                    if t.difference.magnitude.cents >= 100 {
                        Tip("Você mandou \(BRL.format(t.difference.magnitude)) \(t.difference.isNegative ? "a menos" : "a mais") do que as parcelas pediam.").padding(.top, 14)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8)
                Block("Próximos meses") { chart(t.months) }
                Block("Compras", note: "A cada mês pago, eu avanço as parcelas sozinho.") {
                    ForEach(open) { row($0) }
                    add
                }
                if !done.isEmpty { Block("Já quitadas") { ForEach(done) { row($0) } } }
            } else {
                Block(top: 12) {
                    Tip("Anote cada compra com o número de parcelas. Eu mostro quanto falta, até quando vai e quanto cai em cada mês.")
                    add
                }
            }
            Block("O que você já mandou", note: t.sent.isEmpty ? "O banco ainda não mostrou nenhum pagamento."
                  : "\(BRL.format(t.total)) em \(t.sent.count == 1 ? "1 pagamento" : "\(t.sent.count) pagamentos") que o banco mostrou.") {
                ForEach(t.sent) { x in Row(minHeight: 60) { TwoLines(title: x.day.long, sub: ""); Amount(BRL.format(x.spent)) } }
            }
            Block(top: 16) { Button("Editar a conta") { openSheet(.conta(id)) }.buttonStyle(.big(.plain, height: 48)) }
        }
    }

    private var add: some View {
        VStack(spacing: 6) {
            Button("Colar uma lista") { openSheet(.colarCompras(id)) }.buttonStyle(.big(.quiet, height: 50))
            Button("Anotar uma compra") { openSheet(.compra(billId: id, itemId: nil)) }.buttonStyle(.big(.plain, height: 48))
        }
        .padding(.top, 16)
    }

    private func row(_ l: Engine.Tab.Line) -> some View {
        Button { openSheet(.compra(billId: id, itemId: l.item.id)) } label: {
            Row {
                TwoLines(title: l.item.title, sub: sub(l))
                Amount(BRL.format(l.item.amount), color: l.left.cents > 0 || l.item.count == nil ? Tone.ink : Tone.muted)
            }
        }
        .buttonStyle(.press)
    }

    private func sub(_ l: Engine.Tab.Line) -> String {
        guard let n = l.item.count, let end = l.end else { return "Todo mês" }
        if l.left.cents == 0 { return n == 1 ? "Paga" : "As \(n) pagas" }
        if n == 1 { return "Uma vez só, em \(MonthKey.name(end))" }
        return "\(l.done == 0 ? "Nenhuma" : "\(l.done)") de \(n) \(l.done > 1 ? "pagas" : "paga"), faltam \(BRL.format(l.left)) até \(MonthKey.name(end))"
    }

    private func chart(_ months: [Engine.Tab.Month]) -> some View {
        Chart(months) { m in
            BarMark(x: .value("Mês", String(MonthKey.name(m.key).prefix(3))), y: .value("Valor", m.amount.reais), width: .ratio(0.8))
                .foregroundStyle(Tone.petrol)
                .cornerRadius(6)
                .annotation(position: .top) { Text(BRL.rounded(m.amount)).font(.body(11, .semibold)).foregroundStyle(Tone.ink) }
        }
        .chartYAxis(.hidden)
        .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.body(13, .semibold)).foregroundStyle(Tone.muted) } }
        .frame(height: 150)
    }
}

// MARK: - Folhas

struct ItemSheet: View {
    var billId: String
    var itemId: String?
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var value = ""
    @State private var monthly = false
    @State private var count = 1
    /// A parcela que cai no próximo mês a pagar.
    @State private var now = 1
    @State private var loaded = false

    private var bill: Bill? { store.data.bills.first { $0.id == billId } }
    private var saved: Bill.Item? { bill?.items?.first { $0.id == itemId } }
    private var from: String { bill.map { store.engine.tab(of: $0).from } ?? store.engine.next.key }
    private var amount: Money { BRL.parse(value) ?? .zero }
    private var name: String { title.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        SheetBody(saved?.title ?? "Nova compra", sub: bill?.name) {
            Field(label: "O que foi", text: $title, prompt: "Geladeira, passagem, assinatura")
            Field(label: "Valor de cada parcela, em R$", text: $value, prompt: "0,00", keyboard: .decimalPad)
            Toggle(isOn: $monthly.animation(Motion.card)) { TwoLines(title: "Vem todo mês", sub: "Assinatura, sem data pra acabar") }.tint(Tone.petrol)
            if !monthly {
                Stepper(count == 1 ? "Em 1 vez" : "Em \(count) vezes", value: $count, in: 1...99).font(.body(16, .semibold)).foregroundStyle(Tone.ink)
                    .onChange(of: count) { now = min(now, count + 1) }
                Stepper(now > count ? "Já está paga" : "Em \(MonthKey.name(from)) cai a \(now)ª", value: $now, in: 1...(count + 1)).font(.body(16, .semibold)).foregroundStyle(Tone.ink)
                if amount.cents > 0, now <= count {
                    let left = count - now + 1
                    Text("\(left == 1 ? "Falta 1" : "Faltam \(left)"), \(BRL.format(amount * left)).").font(.body(14)).foregroundStyle(Tone.soft)
                }
            }
            Button("Salvar", action: save).buttonStyle(.big()).disabled(name.isEmpty || amount.cents <= 0).padding(.top, 6)
            if let s = saved {
                Button("Apagar compra") { put("\(s.title) apagada") { $0.filter { $0.id != s.id } } }.buttonStyle(.big(.danger, height: 48))
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let s = saved else { return }
            title = s.title
            value = s.amount.fieldText
            monthly = s.count == nil
            count = s.count ?? 1
            now = min(max(MonthKey.index(from) - MonthKey.index(s.first) + 1, 1), count + 1)
        }
    }

    private func save() {
        let first = monthly ? saved?.first ?? from : MonthKey.shift(from, 1 - now)
        let x = Bill.Item(id: saved?.id ?? UUID().uuidString, title: name, amount: amount, count: monthly ? nil : count, first: first, note: saved?.note)
        put("\(x.title): \(BRL.format(x.amount))") { list in list.contains { $0.id == x.id } ? list.map { $0.id == x.id ? x : $0 } : list + [x] }
    }

    private func put(_ text: String, _ edit: ([Bill.Item]) -> [Bill.Item]) {
        let items = edit(bill?.items ?? []), month = from
        store.setItems(items, of: billId, from: month, text)
        dismiss()
    }
}

struct PasteItemsSheet: View {
    var billId: String
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var found: [Bill.Item] = []
    /// O texto que o servidor já leu. Diferente do campo, ainda falta ler.
    @State private var read = ""
    @State private var problem: String?

    var body: some View {
        let bill = store.data.bills.first { $0.id == billId }
        let from = bill.map { store.engine.tab(of: $0).from } ?? store.engine.next.key
        SheetBody("Colar a lista", sub: "Uma compra por linha. A parcela escrita é a de \(MonthKey.name(from)).") {
            TextField("Geladeira 3/10 249,90", text: $text, axis: .vertical)
                .lineLimit(5...10)
                .font(.body(16))
                .padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel("Compras")
            ForEach(found) { x in
                PairRow("\(x.title), \(x.count.map { "\(x.number(in: from) ?? 1) de \($0)" } ?? "todo mês")", BRL.format(x.amount))
            }
            if let problem { Text(problem).font(.body(14)).foregroundStyle(Tone.red) }
            Button(found.isEmpty ? "Anotar" : found.count == 1 ? "Anotar 1 compra" : "Anotar \(found.count) compras") {
                let items = (bill?.items ?? []) + found
                store.setItems(items, of: billId, from: from, found.count == 1 ? "1 compra anotada" : "\(found.count) compras anotadas")
                dismiss()
            }
            .buttonStyle(.big())
            .disabled(found.isEmpty || read != text)
        }
        .task(id: text) { await look(text, from) }
    }

    private func look(_ asked: String, _ month: String) async {
        guard !asked.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            found = []
            problem = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        do {
            let list = try await store.read(items: asked, month: month)
            guard !Task.isCancelled else { return }
            found = list
            read = asked
            problem = nil
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }
}

extension AppStore {
    func setItems(_ items: [Bill.Item], of billId: String, from month: String, _ text: String) {
        change(text, action: .items(billId: billId, items: items, month: month)) { d in
            if let i = d.bills.firstIndex(where: { $0.id == billId }) { d.bills[i].items = items.isEmpty ? nil : items }
        }
    }
}
