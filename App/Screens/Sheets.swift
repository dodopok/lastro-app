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
            if t.source == .manual || t.isByHand {
                Button("Apagar") {
                    store.change(t.isOut ? "Gasto apagado" : "Recebimento apagado") { $0.transactions.removeAll { $0.id == t.id } }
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
                    store.change("\(t.title): \(store.name(c))", action: .recategorize(id: t.id, category: c, similar: similar)) { d in d.preview(t.id) { $0.category = c } }
                }
            }
        }
    }

    private func origin(_ t: Tx) -> String {
        let from = switch t.source {
        case .banco: "Lido no banco"
        case .aviso where t.isByHand: "Você anotou, espera o banco confirmar"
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

extension AppData {
    /// Como o lançamento fica enquanto o servidor não responde. Uma pergunta respondida sai da fila na hora.
    mutating func preview(_ id: String, _ edit: (inout Tx) -> Void) {
        guard let i = transactions.firstIndex(where: { $0.id == id }) else { return }
        transactions[i].question = nil
        transactions[i].edited = true
        edit(&transactions[i])
    }
}

// MARK: - Uma conta

struct BillSheet: View {
    var id: String?
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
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
            if let s = saved, e.state(of: s, in: e.pending(s)) == .open {
                // O código que o servidor fez leva o valor do mês. Sem ele, vai o que está guardado.
                let ready = e.payment(for: s), code = ready?.code ?? (ready?.waits == true || s.pix?.isEmpty != false ? nil : s.pix)
                HStack(spacing: 10) {
                    if let p = code {
                        Button { UIPasteboard.general.string = p; store.say("Pix copiado"); dismiss() } label: { Label("Copiar Pix", systemImage: "doc.on.doc") }.buttonStyle(.big(height: 52))
                    }
                    Button("Já paguei") { mark(s, .paid, "\(s.name): paga") }.buttonStyle(.big(code == nil ? .primary : .quiet, height: 52))
                }
                Button("Pular em \(e.pending(s).name)") { mark(s, .skipped, "\(s.name) pulada em \(e.pending(s).name)") }.buttonStyle(.big(.plain, height: 44))
            }
            Field(label: "Nome", text: $b.name, prompt: "Internet, aluguel, escola")
            if b.hasItems {
                Text("O valor vem das compras: \(BRL.format(e.amount(of: b, in: e.next))) em \(e.next.name).").font(.body(14)).foregroundStyle(Tone.soft)
            } else {
                Field(label: "Valor em R$", text: $value, prompt: "0,00", keyboard: .decimalPad)
            }
            if !store.data.incomes.isEmpty {
                FormLabel("Pagar com qual salário")
                Flow { ForEach(store.data.incomes.filter { $0.id == b.incomeId || $0.isActive(e.next.key) }) { i in Chip(title: i.name, on: b.incomeId == i.id) { b.incomeId = b.incomeId == i.id ? nil : i.id } } }
            }
            FormLabel("Categoria")
            CategoryChips(selected: b.category) { b.category = $0 }
            if let n = b.dueDay {
                Stepper("Vence dia \(n)", value: Binding(get: { n }, set: { b.dueDay = $0 }), in: 1...31).font(.body(16, .semibold)).foregroundStyle(Tone.ink)
                Button("Sem dia certo") { b.dueDay = nil }.buttonStyle(.big(.plain, height: 44))
            } else {
                Button("Avisar antes de vencer") { b.dueDay = 10 }.buttonStyle(.big(.quiet, height: 50))
            }
            if b.category == .dividas, !b.hasItems { Field(label: "Quanto falta no total, em R$", text: $left, prompt: "0,00", keyboard: .decimalPad) }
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
                if s.category == .dividas, s.cardId == nil {
                    Button("Ver compras e parcelas") { dismiss(); router.go(.divida(s.id)) }.buttonStyle(.big(.quiet, height: 50))
                }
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
        let e = store.engine, c = e.pending(s)
        switch e.state(of: s, in: c) {
        case .paid(let m, let day?): return "Paga em \(day.long): \(BRL.format(m))"
        case .paid(_, nil): return "Você marcou como paga em \(c.name)"
        case .skipped: return "Pulada em \(c.name)"
        case .open: return "Em aberto em \(c.name)"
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
        let key = store.engine.pending(s).key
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
    /// Uma entrada nova que já vem com parte preenchida.
    var draft: Income?
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Desde que mês o valor novo vale. Vazio corrige o de sempre.
    @State private var since: String?
    @State private var leaving = false
    @State private var lastMonth = ""
    /// Quem entra no lugar, na mesma folha.
    @State private var successor: Income?
    @State private var i = Income(name: "", amount: .zero, rule: .businessDay(5))
    @State private var value = ""
    @State private var extra = ""
    @State private var reason = ""
    @State private var matcher = ""
    @State private var loaded = false

    private var saved: Income? { store.data.incomes.first { $0.id == id } }

    var body: some View {
        let e = store.engine, next = e.next
        SheetBody(saved?.name ?? "Nova entrada", sub: status) {
            Field(label: "Nome", text: $i.name, prompt: "Salário, assinaturas do meu app")
            Toggle(isOn: Binding(get: { i.varies }, set: { on in withAnimation(Motion.card) { i.variable = on ? true : nil } })) {
                TwoLines(title: "O valor varia", sub: "Só entra no plano depois que cair")
            }
            .tint(Tone.petrol)
            if !i.varies { Field(label: "Valor em R$", text: $value, prompt: "0,00", keyboard: .decimalPad) }
            if let s = saved, isNewAmount {
                FormLabel("Era \(BRL.format(s.amount(at: next.key))). O novo valor vale a partir de:")
                Flow {
                    ForEach(months(4), id: \.self) { k in Chip(title: payLabel(k), on: since == k) { since = k } }
                    Chip(title: "Sempre foi esse", on: since == nil) { since = nil }
                }
            }
            if saved == nil, i.from != nil {
                Picker("Começa a contar em", selection: Binding(get: { i.from ?? next.key }, set: { i.from = $0 })) {
                    ForEach(months(13), id: \.self) { Text(monthLabel($0)).tag($0) }
                }
                .font(.body(16, .semibold)).tint(Tone.petrol)
            }
            RulePicker(rule: $i.rule)
            if !i.varies {
                Field(label: "Vem algo a mais só em \(next.name)? Em R$", text: $extra, prompt: "0,00", keyboard: .decimalPad)
                if BRL.parse(extra)?.cents ?? 0 > 0 { Field(label: "O que é", text: $reason, prompt: "13º, férias, bônus") }
            }
            Field(label: "Como aparece no extrato", text: $matcher, prompt: "Parte do nome de quem paga")
            Button("Salvar", action: save).buttonStyle(.big())
                .disabled(i.name.trimmingCharacters(in: .whitespaces).isEmpty || (!i.varies && BRL.parse(value) == nil)).padding(.top, 6)
            if let s = saved, !s.varies { job(s) }
            if let s = saved {
                Button("Apagar entrada") {
                    store.change("\(s.name) apagada") { d in
                        d.incomes.removeAll { $0.id == s.id }
                        for k in d.incomes.indices where d.incomes[k].replaces == s.id { d.incomes[k].replaces = nil }
                        for k in d.bills.indices where d.bills[k].incomeId == s.id { d.bills[k].incomeId = nil }
                        for k in d.transactions.indices where d.transactions[k].incomeId == s.id { d.transactions[k].incomeId = nil }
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
            if let s = saved ?? draft { i = s }
            value = i.amount(at: next.key).fieldText
            matcher = i.matchers.joined(separator: ", ")
            extra = i.extras[next.key]?.amount.fieldText ?? ""
            reason = i.extras[next.key]?.reason ?? ""
            since = next.key
            lastMonth = e.current.key
        }
        .sheet(item: $successor, onDismiss: { dismiss() }) { IncomeSheet(draft: $0) }
    }

    private var isNewAmount: Bool {
        guard let s = saved, !i.varies, let v = BRL.parse(value) else { return false }
        return v != s.amount(at: store.engine.next.key)
    }

    private var status: String? {
        let now = store.engine.current.key
        if saved == nil, let before = store.income(i.replaces) { return "Entra no lugar de \(before.name). As contas dessa entrada passam pra cá." }
        if let u = saved?.until { return "Conta até \(monthLabel(u).lowercased())." }
        if let f = saved?.from, f > now { return "Começa em \(monthLabel(f).lowercased())." }
        return nil
    }

    private func months(_ n: Int) -> [String] { (0..<n).map { MonthKey.shift(store.engine.current.key, $0) } }

    private func monthLabel(_ k: String) -> String {
        let name = MonthKey.name(k).capitalized
        return MonthKey.year(k) == store.engine.current.year ? name : "\(name) de \(MonthKey.year(k))"
    }

    /// O salário do fim do mês abre o mês seguinte, então a data diz mais que o nome.
    private func payLabel(_ k: String) -> String {
        guard let c = store.engine.cycles.first(where: { $0.key == k }) else { return monthLabel(k) }
        let day = store.engine.payday(of: i, in: c)
        return day.monthName == c.name ? day.long : "\(day.long), no plano de \(c.name)"
    }

    /// Saiu do emprego, quem entrou no lugar, ou voltou.
    @ViewBuilder
    private func job(_ s: Income) -> some View {
        if let last = s.until {
            if !store.data.incomes.contains(where: { $0.replaces == s.id }) {
                Button("Pôr quem entrou no lugar") { successor = replacement(of: s, after: last) }.buttonStyle(.big(.quiet, height: 50))
            }
            Button("Voltar a contar") { end(s, nil, "\(s.name) voltou"); dismiss() }.buttonStyle(.big(.quiet, height: 50))
        } else if leaving {
            Picker("Último pagamento que você recebe de lá", selection: $lastMonth) {
                ForEach(months(7), id: \.self) { Text(payLabel($0)).tag($0) }
            }
            .font(.body(16, .semibold)).tint(Tone.petrol)
            Text("Até lá nada muda. De \(MonthKey.name(MonthKey.shift(lastMonth, 1))) em diante \(s.name) sai do plano, e o que já caiu continua no histórico.")
                .font(.body(14)).foregroundStyle(Tone.soft)
            let text = "\(s.name) conta até \(MonthKey.name(lastMonth))"
            Button("Salvar e pôr o novo emprego") { end(s, lastMonth, text); successor = replacement(of: s, after: lastMonth) }.buttonStyle(.big())
            Button("Salvar, ainda não tenho outro") { end(s, lastMonth, text); dismiss() }.buttonStyle(.big(.quiet, height: 50))
        } else {
            Button("Saí deste emprego") { withAnimation(Motion.card) { leaving = true } }.buttonStyle(.big(.quiet, height: 50))
        }
    }

    private func end(_ s: Income, _ month: String?, _ text: String) {
        store.change(text) { d in if let k = d.incomes.firstIndex(where: { $0.id == s.id }) { d.incomes[k].until = month } }
    }

    private func replacement(of s: Income, after month: String) -> Income {
        var x = Income(name: "", amount: .zero, rule: s.rule)
        x.replaces = s.id
        x.from = MonthKey.shift(month, 1)
        return x
    }

    private func save() {
        let key = store.engine.next.key, amount = BRL.parse(value) ?? .zero, before = saved
        i.name = i.name.trimmingCharacters(in: .whitespaces)
        i.matchers = matcher.pieces
        var text = "\(i.name): \(BRL.format(amount))"
        if i.varies {
            text = "\(i.name) salva"
        } else if before == nil {
            i.amount = amount
        } else if isNewAmount {
            if let since {
                i.changes = (i.changes ?? [:]).filter { $0.key < since }.merging([since: amount]) { $1 }
                text += " a partir de \(MonthKey.name(since))"
            } else {
                i.amount = amount
                i.changes = nil
            }
        }
        if !i.varies, let x = BRL.parse(extra), x.cents > 0 {
            i.extras[key] = .init(amount: x, reason: reason.isEmpty ? "extra" : reason)
        } else { i.extras[key] = nil }
        let income = i, isNews = before.map { $0.matchers != income.matchers || $0.varies != income.varies } ?? true
        // Nome novo no extrato: o servidor procura o que já chegou desta entrada.
        store.change(text, action: isNews ? .claim(incomeId: income.id) : nil) { d in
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
                let who = name.trimmingCharacters(in: .whitespaces), clues = matcher.pieces
                let money = bill == nil ? BRL.parse(allowance).flatMap { $0.cents > 0 ? $0 : nil } : nil
                let new = money.map { Bill(name: "Mesada: \(who)", category: .parceiro, amount: $0, incomeId: store.data.settings.anchorIncomeId) }
                store.change("\(who) salvo") { d in
                    var p = d.partner ?? Partner(name: who)
                    p.name = who
                    p.matchers = clues
                    if let new {
                        d.bills.append(new)
                        p.allowanceBillId = new.id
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

// MARK: - Recebi

/// Dinheiro que já caiu na conta e o Meu Pluggy ainda não mostrou.
struct ReceivedSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var id: String?
    @State private var amount = Money.zero
    @State private var name = ""
    @State private var yesterday = false
    @State private var loaded = false
    @State private var found: NotedAnswer.Noted?

    private struct Ask: Equatable { var id: String?; var amount: Money; var day: Day }

    private var day: Day { yesterday ? store.today.adding(days: -1) : store.today }
    private var income: Income? { store.data.incomes.first { $0.id == id } }
    private var title: String { name.trimmingCharacters(in: .whitespaces) }

    /// Primeiro o que tem valor certo e cai mais perto de hoje.
    private var list: [Income] {
        let e = store.engine
        return store.data.incomes.filter { $0.enabled && ($0.isActive(e.current.key) || $0.isActive(e.next.key)) }
            .map { ($0, e.due($0)) }
            .sorted { a, b in (a.0.varies ? 1 : 0, a.1.gap, -a.1.amount.cents) < (b.0.varies ? 1 : 0, b.1.gap, -b.1.amount.cents) }.map(\.0)
    }

    var body: some View {
        SheetBody("Recebi", sub: "Anote o que já caiu na conta. Quando o banco mostrar, eu junto os dois.") {
            FormLabel("De onde veio")
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(list) { i in Chip(title: i.name, on: i.id == id) { pick(i) } }
                    Chip(title: "Outro", on: id == nil) { pick(nil) }
                }
            }
            .scrollIndicators(.hidden)
            if income == nil { Field(label: "O que é", text: $name, prompt: "Venda, serviço, reembolso") }
            Text(BRL.format(amount)).font(.display(52)).tracking(-2).monospacedDigit().foregroundStyle(amount.cents == 0 ? Tone.field : Tone.ink)
                .contentTransition(.numericText(value: Double(amount.cents))).lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
            Keypad(value: $amount)
            Text(income == nil ? "Ponha o valor exato, com centavos. É por ele que eu reconheço quando o banco mostrar." : "Se souber o valor exato, melhor. Se não, o banco corrige depois.")
                .font(.body(14)).foregroundStyle(Tone.soft)
            Flow {
                Chip(title: "Hoje", on: !yesterday) { yesterday = false }
                Chip(title: "Ontem", on: yesterday) { yesterday = true }
            }
            if let found { Tip(note(found)) }
            Button(found?.same == false ? "Anotar mais um" : "Anotar") { save() }
                .buttonStyle(.big())
                .disabled(amount.cents == 0 || found?.same == true)
        }
        .presentationDetents([.large])
        .task(id: Ask(id: id, amount: amount, day: day)) { await check() }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            pick(list.first)
        }
    }

    /// Pergunta se isto já está anotado. Sem resposta, dá para anotar assim mesmo.
    private func check() async {
        found = nil
        guard amount.cents > 0 else { return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled, let n = try? await store.noted(incomeId: id, amount: amount, day: day), !Task.isCancelled else { return }
        withAnimation(Motion.card) { found = n }
    }

    private func note(_ n: NotedAnswer.Noted) -> String {
        guard let t = store.data.transactions.first(where: { $0.id == n.id }) else { return n.same ? "Já está anotado." : "Já tem um recebimento perto deste dia." }
        let what = "\(t.title), \(BRL.format(t.amount)) em \(t.day.long)."
        return n.same ? "Já está anotado: \(what)" : "Já tem um recebimento perto deste dia: \(what) Só anote se for outro depósito."
    }

    private func pick(_ i: Income?) {
        id = i?.id
        amount = i.map { store.engine.due($0).amount } ?? .zero
    }

    private func save() {
        let known = income != nil
        store.change("\(income?.name ?? (title.isEmpty ? "Recebimento" : title)): \(BRL.format(amount))",
                     action: .receive(amount: amount, incomeId: id, name: title, day: day))
        dismiss()
        // Salário na conta: a hora de pagar é agora, antes de gastar.
        guard known, !router.showsPay else { return }
        Task {
            await store.flush()
            if !store.engine.payNow.isEmpty, !router.showsPay { router.go(.pagar) }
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
