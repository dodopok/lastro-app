import LastroKit
import SwiftUI

// MARK: - Um lançamento

struct TransactionSheet: View {
    var id: String
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var similar = true

    var body: some View {
        if let t = store.data.transactions.first(where: { $0.id == id }) { content(t) }
    }

    private func same(_ t: Tx) -> Int {
        store.data.transactions.filter { $0.title == t.title && $0.id != t.id && !$0.edited && $0.billId == nil }.count
    }

    private func content(_ t: Tx) -> some View {
        SheetBody(t.title) {
            VStack(alignment: .leading, spacing: 4) {
                Text((t.isOut ? "" : "+ ") + BRL.format(t.amount.magnitude)).font(.display(42)).tracking(-1.4).monospacedDigit().foregroundStyle(t.isOut ? Tone.ink : Tone.green)
                Text(t.raw).font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundStyle(Tone.ink).textSelection(.enabled)
                Text(origin(t)).font(.body(14)).foregroundStyle(Tone.muted)
            }
            if t.refundPairId != nil {
                Tip("Compra e estorno se cancelam, então nenhum dos dois conta.")
            } else {
                Text("Categoria").font(.display(17, bold: true)).foregroundStyle(Tone.ink)
                let n = same(t)
                if n > 0 {
                    Toggle(isOn: $similar) { Text(n == 1 ? "Mudar também o outro igual" : "Mudar também os outros \(n) iguais").font(.body(15)).foregroundStyle(Tone.ink) }.tint(Tone.petrol)
                }
                categories(t, similar: similar && n > 0)
                Toggle(isOn: Binding(get: { !t.ignored }, set: { on in
                    edit(t.id, on ? "Voltou pra conta" : "Fora da conta") { $0.ignored = !on }
                })) { Text("Contar no mês").font(.body(16, .semibold)).foregroundStyle(Tone.ink) }
                .tint(Tone.petrol)
                .padding(.top, 6)
            }
            Button("Pronto") { dismiss() }.buttonStyle(.big())
            if t.source == .manual {
                Button("Apagar") {
                    store.change("Gasto apagado") { $0.transactions.removeAll { $0.id == t.id } }
                    dismiss()
                }
                .buttonStyle(.big(.danger, height: 48))
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private func categories(_ t: Tx, similar: Bool) -> some View {
        let options: [Cat] = t.isOut ? Cat.choices + (store.data.partner == nil ? [] : [.parceiro]) + [.proprias] : [.renda, .proprias] + Cat.flexible
        Flow {
            ForEach(options) { c in
                Chip(title: store.name(c), on: c == t.category) {
                    guard c != t.category else { return }
                    store.change("\(t.title): \(store.name(c))") { $0.recategorize(t.id, to: c, alsoSimilar: similar) }
                }
            }
        }
    }

    private func origin(_ t: Tx) -> String {
        let from = switch t.source {
        case .banco: "Lido no banco"
        case .aviso: "Chegou por aviso, espera o banco confirmar"
        case .manual: "Você anotou"
        case .arquivo: "Veio de um arquivo"
        }
        var s = "\(t.day.full). \(from)"
        if let c = store.card(t.cardId) { s += ", cartão \(c.name)" }
        return s
    }

    private func edit(_ id: String, _ message: String, _ body: @escaping (inout Tx) -> Void) {
        store.change(message) { d in if let i = d.transactions.firstIndex(where: { $0.id == id }) { body(&d.transactions[i]) } }
    }
}

// MARK: - Uma conta

struct BillSheet: View {
    var id: String?
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var b = Bill(name: "", category: .casa, amount: .zero)
    @State private var value = ""
    @State private var left = ""
    @State private var matcher = ""
    @State private var pix = ""
    @State private var loaded = false

    private var saved: Bill? { store.data.bills.first { $0.id == id } }

    var body: some View {
        let e = store.engine
        SheetBody(saved?.name ?? "Nova conta", sub: status) {
            if let s = saved, e.state(of: s, in: e.current) == .open {
                HStack(spacing: 10) {
                    if let p = s.pix, !p.isEmpty {
                        Button { UIPasteboard.general.string = p; store.say("Pix copiado"); dismiss() } label: { Label("Copiar Pix", systemImage: "doc.on.doc") }.buttonStyle(.big(height: 52))
                    }
                    Button("Já paguei") { mark(s, .paid, "\(s.name): paga") }.buttonStyle(.big(s.pix?.isEmpty == false ? .quiet : .primary, height: 52))
                }
                Button("Pular em \(e.current.name)") { mark(s, .skipped, "\(s.name) pulada em \(e.current.name)") }.buttonStyle(.big(.plain, height: 44))
            }
            Field(label: "Nome", text: $b.name, prompt: "Internet, aluguel, escola")
            Field(label: "Valor em R$", text: $value, prompt: "0,00", keyboard: .decimalPad)
            if !store.data.incomes.isEmpty {
                FormLabel("Pagar com qual salário")
                Flow { ForEach(store.data.incomes) { i in Chip(title: i.name, on: b.incomeId == i.id) { b.incomeId = b.incomeId == i.id ? nil : i.id } } }
            }
            FormLabel("Categoria")
            CategoryChips(selected: b.category) { b.category = $0 }
            if b.category == .dividas { Field(label: "Quanto falta no total, em R$", text: $left, prompt: "0,00", keyboard: .decimalPad) }
            if !store.data.cards.isEmpty {
                FormLabel("É a fatura de um cartão?")
                Flow {
                    Chip(title: "Não", on: b.cardId == nil) { b.cardId = nil }
                    ForEach(store.data.cards) { c in Chip(title: c.name, on: b.cardId == c.id) { b.cardId = c.id } }
                }
            }
            Field(label: "Como aparece no extrato", text: $matcher, prompt: "Parte do nome, ex.: TELEFONICA")
            Field(label: "Pix ou código pra pagar", text: $pix, prompt: "Opcional")
            Button("Salvar", action: save).buttonStyle(.big()).disabled(b.name.trimmingCharacters(in: .whitespaces).isEmpty || BRL.parse(value) == nil).padding(.top, 6)
            if let s = saved {
                Button("Apagar conta") {
                    store.change("\(s.name) apagada") { d in
                        d.bills.removeAll { $0.id == s.id }
                        if d.partner?.allowanceBillId == s.id { d.partner?.allowanceBillId = nil }
                    }
                    dismiss()
                }
                .buttonStyle(.big(.danger, height: 48))
            }
        }
        .onAppear(perform: load)
    }

    private var status: String? {
        guard let s = saved else { return "Entra no plano de todo mês." }
        let e = store.engine
        switch e.state(of: s, in: e.current) {
        case .paid(let m, let day?): return "Paga em \(day.long): \(BRL.format(m))"
        case .paid(_, nil): return "Você marcou como paga em \(e.current.name)"
        case .skipped: return "Pulada em \(e.current.name)"
        case .open: return "Em aberto em \(e.current.name)"
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let s = saved { b = s } else { b.incomeId = store.anchor?.id }
        value = b.amount.fieldText
        left = b.debtLeft?.fieldText ?? ""
        matcher = b.matchers.joined(separator: ", ")
        pix = b.pix ?? ""
    }

    private func save() {
        b.name = b.name.trimmingCharacters(in: .whitespaces)
        b.amount = BRL.parse(value) ?? .zero
        b.debtLeft = b.category == .dividas ? BRL.parse(left).flatMap { $0.cents > 0 ? $0 : nil } : nil
        b.matchers = matcher.pieces
        b.pix = pix.isEmpty ? nil : pix
        let bill = b
        store.change("\(bill.name): \(BRL.format(bill.amount))") { d in
            if let i = d.bills.firstIndex(where: { $0.id == bill.id }) { d.bills[i] = bill } else { d.bills.append(bill) }
        }
        dismiss()
    }

    private func mark(_ s: Bill, _ m: Bill.Mark, _ text: String) {
        let key = store.engine.current.key
        store.change(text) { d in if let i = d.bills.firstIndex(where: { $0.id == s.id }) { d.bills[i].marks[key] = m } }
        dismiss()
    }
}

extension String {
    /// "ENEL, LUZ" vira duas pistas.
    var pieces: [String] { split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 2 } }
}

// MARK: - Uma entrada

/// Quando cai: dia útil do começo, do fim ou dia fixo.
struct RulePicker: View {
    @Binding var rule: PayRule
    var body: some View {
        let presets: [PayRule] = [.businessDay(1), .businessDay(5), .businessDayFromEnd(2), .businessDayFromEnd(1)]
        FormLabel("Quando cai")
        Flow {
            ForEach(presets, id: \.self) { r in Chip(title: r.text.prefix(1).uppercased() + r.text.dropFirst(), on: rule == r) { rule = r } }
            Chip(title: isDay ? rule.text.prefix(1).uppercased() + rule.text.dropFirst() : "Um dia fixo", on: isDay) { if !isDay { rule = .day(5) } }
        }
        if case .day(let n) = rule {
            Stepper("Dia \(n)", value: Binding(get: { n }, set: { rule = .day($0) }), in: 1...31).font(.body(16, .semibold)).foregroundStyle(Tone.ink)
        }
    }
    private var isDay: Bool { if case .day = rule { true } else { false } }
}

struct IncomeSheet: View {
    var id: String?
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var i = Income(name: "", amount: .zero, rule: .businessDay(5))
    @State private var value = ""
    @State private var extra = ""
    @State private var reason = ""
    @State private var matcher = ""
    @State private var loaded = false

    private var saved: Income? { store.data.incomes.first { $0.id == id } }

    var body: some View {
        let next = store.engine.next
        SheetBody(saved?.name ?? "Nova entrada") {
            Field(label: "Nome", text: $i.name, prompt: "Salário, aluguel que recebo")
            Field(label: "Valor em R$", text: $value, prompt: "0,00", keyboard: .decimalPad)
            RulePicker(rule: $i.rule)
            Field(label: "Vem algo a mais só em \(next.name)? Em R$", text: $extra, prompt: "0,00", keyboard: .decimalPad)
            if BRL.parse(extra)?.cents ?? 0 > 0 { Field(label: "O que é", text: $reason, prompt: "13º, férias, bônus") }
            Field(label: "Como aparece no extrato", text: $matcher, prompt: "Parte do nome de quem paga")
            Button("Salvar", action: save).buttonStyle(.big()).disabled(i.name.trimmingCharacters(in: .whitespaces).isEmpty || BRL.parse(value) == nil).padding(.top, 6)
            if let s = saved {
                Button("Apagar entrada") {
                    store.change("\(s.name) apagada") { d in
                        d.incomes.removeAll { $0.id == s.id }
                        for k in d.bills.indices where d.bills[k].incomeId == s.id { d.bills[k].incomeId = nil }
                        if d.settings.anchorIncomeId == s.id { d.settings.anchorIncomeId = d.incomes.first?.id }
                    }
                    dismiss()
                }
                .buttonStyle(.big(.danger, height: 48))
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let s = saved { i = s }
            value = i.amount.fieldText
            matcher = i.matchers.joined(separator: ", ")
            extra = i.extras[next.key]?.amount.fieldText ?? ""
            reason = i.extras[next.key]?.reason ?? ""
        }
    }

    private func save() {
        let key = store.engine.next.key
        i.name = i.name.trimmingCharacters(in: .whitespaces)
        i.amount = BRL.parse(value) ?? .zero
        i.matchers = matcher.pieces
        if let x = BRL.parse(extra), x.cents > 0 {
            i.extras[key] = .init(amount: x, reason: reason.isEmpty ? "extra" : reason)
        } else { i.extras[key] = nil }
        let income = i
        store.change("\(income.name): \(BRL.format(income.amount))") { d in
            if let k = d.incomes.firstIndex(where: { $0.id == income.id }) { d.incomes[k] = income } else { d.incomes.append(income) }
            if d.settings.anchorIncomeId == nil { d.settings.anchorIncomeId = income.id }
        }
        dismiss()
    }
}

// MARK: - Um cartão

struct CardSheet: View {
    var id: String?
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var c = Card(name: "")
    @State private var closing = 25
    @State private var due = 5
    @State private var knowsDays = false
    @State private var cap = ""
    @State private var matcher = ""
    @State private var loaded = false

    var body: some View {
        let saved = store.data.cards.first { $0.id == id }
        SheetBody(saved?.name ?? "Novo cartão") {
            Field(label: "Nome", text: $c.name, prompt: "Nubank, Itaú, Atacadão")
            Toggle(isOn: $knowsDays.animation(Motion.card)) { Text("Sei quando fecha e vence").font(.body(16, .semibold)).foregroundStyle(Tone.ink) }.tint(Tone.petrol)
            if knowsDays {
                Stepper("Fecha dia \(closing)", value: $closing, in: 1...31).font(.body(16, .semibold)).foregroundStyle(Tone.ink)
                Stepper("Vence dia \(due)", value: $due, in: 1...31).font(.body(16, .semibold)).foregroundStyle(Tone.ink)
            }
            Field(label: "Teto por fatura, em R$", text: $cap, prompt: "Opcional", keyboard: .decimalPad)
            Field(label: "Como o pagamento aparece no extrato", text: $matcher, prompt: "Ex.: NU PAGAMENTOS")
            Button("Salvar") {
                c.name = c.name.trimmingCharacters(in: .whitespaces)
                c.closingDay = knowsDays ? closing : nil
                c.dueDay = knowsDays ? due : nil
                c.cap = BRL.parse(cap).flatMap { $0.cents > 0 ? $0 : nil }
                c.matchers = matcher.pieces
                let card = c
                store.change("\(card.name) salvo") { d in
                    if let k = d.cards.firstIndex(where: { $0.id == card.id }) { d.cards[k] = card } else { d.cards.append(card) }
                }
                dismiss()
            }
            .buttonStyle(.big())
            .disabled(c.name.trimmingCharacters(in: .whitespaces).isEmpty)
            if let s = saved {
                Button("Apagar cartão") {
                    store.change("\(s.name) apagado") { d in
                        d.cards.removeAll { $0.id == s.id }
                        for k in d.bills.indices where d.bills[k].cardId == s.id { d.bills[k].cardId = nil }
                    }
                    dismiss()
                }
                .buttonStyle(.big(.danger, height: 48))
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let saved { c = saved }
            knowsDays = c.closingDay != nil
            closing = c.closingDay ?? 25
            due = c.dueDay ?? 5
            cap = c.cap?.fieldText ?? ""
            matcher = c.matchers.joined(separator: ", ")
        }
    }
}

// MARK: - Par

struct PartnerSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var matcher = ""
    @State private var allowance = ""

    var body: some View {
        let has = store.data.partner != nil, bill = store.data.bills.first { $0.id == store.data.partner?.allowanceBillId }
        SheetBody(has ? store.partnerName : "Dividir com alguém", sub: "Eu separo os Pix de vocês em mesada, fatura e casa.") {
            Field(label: "Nome", text: $name, prompt: "Como você chama")
            Field(label: "Nome completo no Pix", text: $matcher, prompt: "Como aparece no extrato")
            if bill == nil { Field(label: "Mesada por mês, em R$", text: $allowance, prompt: "Opcional", keyboard: .decimalPad) }
            Button("Salvar") {
                store.change("\(name) salvo") { d in
                    var p = d.partner ?? Partner(name: name)
                    p.name = name.trimmingCharacters(in: .whitespaces)
                    p.matchers = matcher.pieces
                    if bill == nil, let m = BRL.parse(allowance), m.cents > 0 {
                        let b = Bill(name: "Mesada: \(p.name)", category: .parceiro, amount: m, incomeId: d.settings.anchorIncomeId)
                        d.bills.append(b)
                        p.allowanceBillId = b.id
                    }
                    d.partner = p
                }
                dismiss()
            }
            .buttonStyle(.big())
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            if has {
                Button("Parar de dividir") {
                    store.change("Separação desligada") { $0.partner = nil }
                    dismiss()
                }
                .buttonStyle(.big(.danger, height: 48))
            }
        }
        .onAppear {
            guard name.isEmpty, let p = store.data.partner else { return }
            name = p.name
            matcher = p.matchers.joined(separator: ", ")
        }
    }
}

// MARK: - Gasto em dinheiro

struct CashSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var amount = Money.zero
    @State private var category: Cat = .restaurantes

    var body: some View {
        SheetBody("Gasto em dinheiro", sub: "Pix, débito e cartão chegam pelo banco.") {
            Text(BRL.format(amount)).font(.display(52)).tracking(-2).monospacedDigit().foregroundStyle(amount.cents == 0 ? Tone.field : Tone.ink)
                .contentTransition(.numericText(value: Double(amount.cents))).lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
            Flow { ForEach(Cat.flexible) { c in Chip(title: c.name, on: c == category) { category = c } } }
            Keypad(value: $amount)
            Button("Salvar") {
                let t = Tx(day: store.today, amount: -amount, title: category.name, raw: "Dinheiro", category: category, source: .manual, edited: true)
                store.change("\(BRL.format(amount)) em \(category.name)") { $0.transactions.insert(t, at: 0) }
                dismiss()
            }
            .buttonStyle(.big())
            .disabled(amount.cents == 0)
        }
    }
}
