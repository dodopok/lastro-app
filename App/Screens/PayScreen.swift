import LastroKit
import SwiftUI

/// Pagar as contas: no dia do salário, uma por uma, com o Pix pronto para colar no banco.
struct PayScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSheet) private var openSheet
    @State private var pick: String?
    @State private var skipped: [String] = []
    /// A última que foi copiada, e por quanto. O iPhone pode fechar o app enquanto a pessoa está no banco.
    @AppStorage("copiada") private var copied = ""
    @AppStorage("copiada-valor") private var copiedCents = 0

    private var e: Engine { store.engine }

    var body: some View {
        let now = e.payNow, late = e.payWaiting, later = e.payLater, soon = e.paySoon, paid = e.settled
        let turn = next(now, late), rest = now.filter { $0.id != turn?.id }

        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(now: now, paid: paid, kept: late + later.flatMap(\.list)).id("topo")
                    if let turn {
                        PayCard(item: turn, copied: copied == turn.id ? Money(cents: copiedCents) : nil, onCopy: { m in
                            withAnimation(Motion.card) { copied = turn.id; copiedCents = m.cents }
                        }, onDone: { forget() }, onLater: rest.isEmpty || !now.contains(turn) ? nil : { skip(turn, of: now) })
                            .id(turn.id)
                            .padding(.horizontal, 20)
                            .padding(.top, 20)
                            .transition(.opacity)
                    }
                    if !rest.isEmpty { Block("As próximas") { rows(rest) { choose($0, scroll) } } }
                    if !late.isEmpty {
                        Block("Esperam a fatura", note: "O valor já está separado. Eu aviso quando o código chegar.") { rows(late) { choose($0, scroll) } }
                    }
                    ForEach(later) { g in
                        Block("Esperam \(g.income.name)", note: "Cai em \(g.day.long). Já separei estas do que pode gastar.") { rows(g.list) { openSheet(.pix($0.bill.id)) } }
                    }
                    if e.looseInvoices > 0 {
                        Block {
                            Tip(e.looseInvoices == 1 ? "Chegou uma fatura por e-mail e não sei de que conta ela é. Abra Faturas por e-mail na versão web e me diga uma vez."
                                : "Chegaram \(e.looseInvoices) faturas por e-mail e não sei de que contas são. Abra Faturas por e-mail na versão web e me diga uma vez.")
                        }
                    }
                    if !soon.isEmpty {
                        Block("Prepare \(e.next.name)", note: "O próximo salário está previsto pra \(e.next.start.long). Toque numa conta e guarde o Pix uma vez. No dia, é só copiar.") {
                            rows(soon) { openSheet(.pix($0.bill.id)) }
                        }
                    }
                    if !paid.isEmpty { Block("Já pagas") { ForEach(paid) { done($0) } } }
                }
                .padding(.bottom, 40)
            }
        }
        .background(Tone.ground)
        .refreshable { await store.sync(manual: true) }
        .navigationTitle("Pagar as contas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Tone.petrol, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    // MARK: Topo

    private func header(now: [Engine.Payment], paid: [Engine.Settled], kept: [Engine.Payment]) -> some View {
        let left = now.sum(\.amount), gone = paid.sum(\.amount), waiting = kept.sum(\.amount)
        return VStack(alignment: .leading, spacing: 8) {
            if !now.isEmpty {
                Text("Falta pagar").font(.body(17, .semibold)).foregroundStyle(Tone.onDark)
                HeroMoney(value: left, size: 56)
                Text(progress(now.count, paid.count, gone)).font(.body(15)).foregroundStyle(Tone.onDark)
                Meter(progress: Double(gone.cents) / Double(max(gone.cents + left.cents, 1)), color: Tone.wave, height: 8).padding(.top, 6)
            } else if !paid.isEmpty || !kept.isEmpty {
                Text(kept.isEmpty ? "Tudo pago. Pode gastar por dia" : "Por enquanto, tudo pago. Pode gastar por dia").font(.body(17, .semibold)).foregroundStyle(Tone.onDark)
                HeroMoney(value: e.safe.perDay, size: 56)
                Text(until(waiting)).font(.body(15)).foregroundStyle(Tone.onDark)
            } else {
                Text("Quando o salário cair, as contas dele aparecem aqui.").font(.body(16)).foregroundStyle(Tone.onDark)
                Button("Recebi") { openSheet(.recebi) }.buttonStyle(.big(.white, height: 50)).padding(.top, 8)
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) { Tone.petrol.frame(height: 1400) }
    }

    private func progress(_ left: Int, _ paid: Int, _ gone: Money) -> String {
        let rest = left == 1 ? "Só mais 1." : "São \(left), uma por vez."
        guard paid > 0 else { return rest }
        return "\(paid == 1 ? "1 já foi" : "\(paid) já foram"), \(BRL.format(gone)). \(rest)"
    }

    private func until(_ waiting: Money) -> String {
        let day = "Até \(e.next.start.adding(days: -1).long)."
        return waiting.cents > 0 ? "\(day) Já separei \(BRL.rounded(waiting)) pro que ainda falta." : day
    }

    // MARK: A vez

    /// A que a pessoa escolheu, a que ela acabou de copiar, ou a primeira que não ficou pra depois.
    private func next(_ now: [Engine.Payment], _ late: [Engine.Payment]) -> Engine.Payment? {
        (now + late).first { $0.id == pick } ?? now.first { $0.id == copied } ?? now.first { !skipped.contains($0.id) } ?? now.first
    }

    private func forget() {
        withAnimation(Motion.card) {
            copied = ""
            pick = nil
        }
    }

    private func skip(_ x: Engine.Payment, of now: [Engine.Payment]) {
        let list = skipped.filter { id in id != x.id && now.contains { $0.id == id } } + [x.id]
        forget()
        withAnimation(Motion.card) { skipped = list.count >= now.count ? [x.id] : list }
    }

    private func choose(_ x: Engine.Payment, _ scroll: ScrollViewProxy) {
        withAnimation(Motion.card) {
            pick = x.id
            scroll.scrollTo("topo", anchor: .top)
        }
    }

    // MARK: Linhas

    private func rows(_ list: [Engine.Payment], _ action: @escaping (Engine.Payment) -> Void) -> some View {
        ForEach(list) { x in
            Button { action(x) } label: {
                Row {
                    IconTile(symbol: x.bill.cardId == nil ? x.bill.category.symbol : "creditcard")
                    TwoLines(title: x.bill.name, sub: x.note, subColor: x.ready || x.waits ? Tone.muted : Tone.orangeText)
                    Amount(BRL.format(x.amount))
                }
            }
            .buttonStyle(.press)
        }
    }

    private func done(_ x: Engine.Settled) -> some View {
        Button { if let t = x.transactionId { openSheet(.lancamento(t)) } else { openSheet(.conta(x.bill.id)) } } label: {
            Row {
                IconTile(symbol: "checkmark")
                TwoLines(title: x.bill.name, sub: x.note)
                Amount(BRL.format(x.amount), color: Tone.muted)
            }
        }
        .buttonStyle(.press)
    }
}

/// A conta da vez. Copiar, pagar no banco, voltar e marcar.
private struct PayCard: View {
    var item: Engine.Payment
    /// Por quanto foi copiada, se foi.
    var copied: Money?
    var onCopy: (Money) -> Void
    var onDone: () -> Void
    var onLater: (() -> Void)?
    @Environment(AppStore.self) private var store
    @Environment(\.openSheet) private var openSheet
    @State private var text: String?
    @State private var asking = false

    private var amount: Money { text.map { BRL.parse($0) ?? .zero } ?? copied ?? item.amount }

    var body: some View {
        let b = item.bill, was = copied != nil
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                IconTile(symbol: b.cardId == nil ? b.category.symbol : "creditcard")
                VStack(alignment: .leading, spacing: 3) {
                    Text(b.name).font(.display(20)).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
                    Text(note).font(.body(14)).foregroundStyle(Tone.muted)
                }
            }
            if text != nil {
                Field(label: "Valor que vai pagar, em R$", text: Binding(get: { text ?? "" }, set: { text = $0 }), prompt: "0,00", keyboard: .decimalPad)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(BRL.format(amount)).font(.display(34)).monospacedDigit().foregroundStyle(Tone.ink).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 8)
                    Button("Mudar valor") { withAnimation(Motion.quick) { text = amount.fieldText } }
                        .font(.body(15, .semibold)).foregroundStyle(Tone.green).frame(minHeight: 44)
                }
            }
            if item.code != nil {
                Button { copy() } label: { Label(copyTitle, systemImage: "doc.on.doc") }
                    .buttonStyle(.big(was ? .quiet : .primary)).disabled(amount.cents <= 0 || asking)
            } else {
                Button { openSheet(.pix(b.id)) } label: { Label("Guardar o Pix", systemImage: "key") }.buttonStyle(.big(.quiet))
            }
            Button { pay() } label: { Label("Já paguei", systemImage: "checkmark") }
                .buttonStyle(.big(was || item.code == nil ? .primary : .quiet)).disabled(amount.cents <= 0)
            Text(hint).font(.body(14)).foregroundStyle(Tone.soft)
            if let onLater { Button("Deixar pra depois", action: onLater).buttonStyle(.big(.plain, height: 44)) }
        }
        .padding(18)
        .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .sensoryFeedback(.success, trigger: was) { _, new in new }
    }

    private var note: String { item.cycle.key == store.engine.current.key ? item.note : "Ficou de \(item.cycle.name). \(item.note)" }

    private var copyTitle: String {
        if asking { return "Fazendo o código…" }
        if copied != nil { return "Copiar de novo" }
        if item.isBoleto { return "Copiar código de barras" }
        return item.withAmount ? "Copiar Pix de \(BRL.format(amount))" : "Copiar Pix"
    }

    private var hint: String {
        if copied != nil { return "Copiado. Cole no Pix copia e cola do banco, confira o nome e o valor, e volte aqui." }
        if item.code != nil { return "No banco, confira pra quem vai antes de confirmar." }
        if item.waits { return "Quando ela chegar, o código aparece aqui. Pagou por outro caminho? Marque e eu já desconto do saldo." }
        return "Boleto no seu CPF costuma aparecer sozinho no app do banco, em Boletos ou DDA. Pague por lá e marque aqui."
    }

    /// O código que veio na leitura funciona sem internet. Com outro valor, o servidor faz um novo.
    private func copy() {
        let m = amount
        guard let ready = item.code else { return }
        guard item.withAmount, m != item.amount else { return put(ready, m) }
        asking = true
        Task {
            defer { asking = false }
            do {
                guard let new = try await store.code(ready, amount: m) else { return store.say("Não consegui fazer o código com esse valor.") }
                put(new, m)
            } catch { store.say(error.localizedDescription) }
        }
    }

    private func put(_ code: String, _ m: Money) {
        UIPasteboard.general.string = code
        store.say(item.withAmount ? "Pix de \(BRL.format(m)) copiado" : "Código copiado")
        text = nil
        onCopy(m)
    }

    private func pay() {
        let id = item.bill.id, month = item.cycle.key
        store.change("\(item.bill.name): paga", action: .pay(billId: id, month: month, amount: amount, day: store.today)) { d in
            if let i = d.bills.firstIndex(where: { $0.id == id }) { d.bills[i].marks[month] = .paid }
        }
        onDone()
    }
}

// MARK: - Guardar o Pix

/// A chave de quem recebe. Serve para todos os meses.
struct PixSheet: View {
    var id: String
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var options: [KeyAnswer.Option] = []
    @State private var pick: String?
    @State private var problem: String?
    @State private var loaded = false

    private var bill: Bill? { store.data.bills.first { $0.id == id } }
    private var chosen: KeyAnswer.Option? { options.count == 1 ? options[0] : options.first { $0.kind == pick } }

    var body: some View {
        SheetBody("Pix: \(bill?.name ?? "")", sub: "Cole a chave ou um copia e cola.") {
            Field(label: "Chave Pix ou código", text: $text, prompt: "CPF, celular, e-mail, chave aleatória ou copia e cola", mono: true)
            PasteButton(payloadType: String.self) { list in
                guard let s = list.first else { return }
                Task { @MainActor in text = s }
            }
            .tint(Tone.petrol)
            if options.count > 1 {
                FormLabel("Este número serve pros dois. Qual é?")
                Flow { ForEach(options) { o in Chip(title: o.name, on: pick == o.kind) { pick = o.kind } } }
            }
            if let chosen {
                VStack(alignment: .leading, spacing: 4) {
                    Text(chosen.name).font(.body(16, .bold)).foregroundStyle(Tone.ink)
                    Text(chosen.what).font(.body(14)).foregroundStyle(Tone.soft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            if let problem { Text(problem).font(.body(15, .semibold)).foregroundStyle(Tone.red) }
            Button("Guardar", action: save).buttonStyle(.big()).disabled(chosen == nil)
            if bill?.pix?.isEmpty == false {
                Button("Apagar o Pix") {
                    let id = id
                    store.change("Pix de \(bill?.name ?? "") apagado") { d in if let i = d.bills.firstIndex(where: { $0.id == id }) { d.bills[i].pix = nil } }
                    dismiss()
                }
                .buttonStyle(.big(.danger, height: 48))
            }
        }
        .presentationDetents([.medium, .large])
        .task(id: text) { await check() }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            text = bill?.pix ?? ""
        }
    }

    /// Quem entende as chaves é o servidor.
    private func check() async {
        options = []
        pick = nil
        problem = nil
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > 5 else { return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        do {
            let found = try await store.read(key: t)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.card) {
                options = found
                if found.isEmpty { problem = t.hasPrefix("000201") ? "Esse código está incompleto. Copie de novo, inteiro." : "Não reconheci essa chave. Confira se está completa." }
            }
        } catch {
            guard !Task.isCancelled else { return }
            problem = error.localizedDescription
        }
    }

    private func save() {
        guard let new = chosen?.save, let name = bill?.name else { return }
        let id = id
        store.change("Pix de \(name) guardado") { d in if let i = d.bills.firstIndex(where: { $0.id == id }) { d.bills[i].pix = new } }
        dismiss()
    }
}
