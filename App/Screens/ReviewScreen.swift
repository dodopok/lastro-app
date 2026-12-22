import LastroKit
import SwiftUI

/// Uma pergunta por vez, com a resposta mais provável já em destaque.
struct ReviewScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var total = 0
    @State private var answered = 0
    @State private var skipped: [String] = []
    @State private var remember = true
    @State private var drag: CGSize = .zero
    @State private var leaving: CGFloat = 1

    private var queue: [Tx] {
        let q = store.engine.questions
        return q.filter { !skipped.contains($0.id) } + skipped.compactMap { id in q.first { $0.id == id } }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44)
                }
                .foregroundStyle(Tone.ink)
                .accessibilityLabel("Fechar")
                StepBars(count: max(total, 1), index: queue.isEmpty ? total : answered, current: Tone.orange)
                Text(queue.isEmpty ? "" : "\(min(answered + 1, max(total, 1))) de \(max(total, 1))")
                    .font(.body(14, .semibold)).foregroundStyle(Tone.muted).monospacedDigit().frame(minWidth: 48, alignment: .trailing)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 12)
            .padding(.trailing, 8)

            ZStack {
                if let t = queue.first {
                    question(t)
                        .id(t.id)
                        .transition(still ? .opacity : .asymmetric(
                            insertion: .scale(scale: 0.94).combined(with: .opacity),
                            removal: .offset(x: 500 * leaving, y: 20).combined(with: .opacity)))
                } else {
                    Finished(answered: answered) { router.cover = .preparar } home: { router.home() }
                        .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity)
            .animation(Motion.card, value: queue.first?.id)
        }
        .background(Tone.ground)
        .onAppear { if total == 0 { total = queue.count } }
        .onChange(of: store.engine.questions.count) { old, new in
            // Desfazer devolve a pergunta para a fila.
            if new > old { answered = max(0, answered - 1) }
            total = max(total, answered + new)
        }
        .sensoryFeedback(.success, trigger: answered) { $1 > $0 }
    }

    private func question(_ t: Tx) -> some View {
        let ask = Ask.make(t, store)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                bankCard(t, ask)
                Text(ask.title).font(.display(28)).foregroundStyle(Tone.ink).padding(.horizontal, 20).padding(.top, 26)
                    .accessibilityAddTraits(.isHeader)
                Text(ask.detail).font(.body(16)).foregroundStyle(Tone.soft).lineSpacing(3).padding(.horizontal, 20).padding(.top, 8)
                VStack(spacing: 10) {
                    if ask.canRemember {
                        Toggle("Fazer igual da próxima vez", isOn: $remember).font(.body(15)).foregroundStyle(Tone.ink).tint(Tone.petrol).padding(.bottom, 4)
                    }
                    if ask.categories {
                        CategoryChips(selected: nil) { c in give(t, .init(title: "", toast: "Foi pra \(store.name(c))", category: c), 1) }
                    }
                    ForEach(ask.options) { o in
                        OptionButton(title: o.title, detail: o.detail, primary: o.primary) { give(t, o, 1) }
                    }
                    if queue.count > 1 {
                        Button("Ver depois") { skip(t) }.buttonStyle(.big(.plain, height: 48))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 32)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// O que o banco mandou. Arrastar para a direita aceita o destaque; para a esquerda, deixa para depois.
    private func bankCard(_ t: Tx, _ ask: Ask) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t.source == .aviso ? "Chegou por aviso" : "O banco mandou").font(.body(14, .semibold)).foregroundStyle(Tone.muted)
            Text((t.isOut ? "" : "+ ") + BRL.format(ask.shown)).font(.display(36)).tracking(-1).monospacedDigit().foregroundStyle(Tone.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(t.raw).font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(Tone.ink)
            Text(t.day.full).font(.body(14)).foregroundStyle(Tone.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(alignment: drag.width > 0 ? .topLeading : .topTrailing) {
            if abs(drag.width) > 24, let p = ask.options.first(where: \.primary) ?? ask.options.first {
                Text(drag.width > 0 ? p.title : "Ver depois")
                    .font(.body(14, .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(drag.width > 0 ? Tone.petrol : Tone.muted, in: Capsule())
                    .padding(12)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .offset(x: drag.width)
        .rotationEffect(.degrees(still ? 0 : Double(drag.width) / 28), anchor: .bottom)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .gesture(
            DragGesture(minimumDistance: 20)
                .onChanged { g in
                    guard abs(g.translation.width) > abs(g.translation.height) else { return }
                    withAnimation(.interactiveSpring) { drag = g.translation }
                }
                .onEnded { g in
                    let x = g.translation.width
                    let past = abs(x) > 110
                    withAnimation(Motion.card) { drag = .zero }
                    guard past else { return }
                    if x > 0 {
                        if let p = ask.options.first(where: \.primary) { give(t, p, 1) }
                    } else if queue.count > 1 { skip(t) }
                }
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: abs(drag.width) > 110) { $1 }
    }

    private func skip(_ t: Tx) {
        leaving = -1
        withAnimation(Motion.card) {
            skipped.removeAll { $0 == t.id }
            skipped.append(t.id)
        }
    }

    private func give(_ t: Tx, _ o: Ask.Option, _ side: CGFloat) {
        leaving = side
        skipped.removeAll { $0 == t.id }
        answered += 1
        let keep = remember && Ask.canRemember(t)
        let answer = Action.Answer(id: t.id, category: o.category, billId: o.billId, label: o.label, incomeId: o.incomeId, change: o.change, remember: keep)
        store.change(o.toast, action: .answer(answer)) { d in
            d.preview(t.id) { if let c = o.category { $0.category = c } }
        }
    }
}

/// O texto e as respostas de cada tipo de pergunta.
struct Ask {
    struct Option: Identifiable {
        var id: String { title }
        var title: String
        var detail: String?
        var primary = false
        var toast: String
        var category: Cat?
        var billId: String?
        var label: PixLabel?
        var incomeId: String?
        var change: Action.IncomeChange?
    }

    var title: String
    var detail: String
    var shown: Money
    var options: [Option]
    var categories = false
    var canRemember = true

    static func canRemember(_ t: Tx) -> Bool { switch t.question { case .split, .incomeChange: false; default: true } }

    @MainActor
    static func make(_ t: Tx, _ store: AppStore) -> Ask {
        let v = t.amount.magnitude
        switch t.question {
        case .bill(let id):
            let b = store.data.bills.first { $0.id == id }
            let name = b?.name ?? "essa conta"
            return Ask(title: "Isso é \(name)?", detail: "O combinado é \(BRL.format(b?.amount ?? .zero)) e saíram \(BRL.format(v)).", shown: v, options: [
                Option(title: "Sim, é \(name)", detail: "Marca a conta como paga", primary: true, toast: "\(name): pago", billId: id),
                Option(title: "Não, é outra coisa", detail: "Fica em \((b?.category ?? .compras).name), separado da conta", toast: "Ficou separado", category: b?.category ?? .compras),
            ])
        case .incomeChange(let id):
            let i = store.income(id), name = i?.name ?? "essa entrada", usual = i?.amount(at: store.engine.next.key) ?? .zero
            return Ask(title: "\(name) mudou de valor?", detail: "O combinado é \(BRL.format(usual)) e caíram \(BRL.format(v)).", shown: v, options: [
                Option(title: "Sim, agora é esse valor", detail: "Vale deste mês em diante", primary: true, toast: "\(name): \(BRL.format(v))", incomeId: id, change: .always),
                Option(title: "Só desta vez", detail: "No mês que vem volta ao combinado", toast: "\(name): diferente só neste mês", incomeId: id, change: .once),
                Option(title: "É outro dinheiro", detail: "Soma na renda, separado do salário", toast: "Entrou como renda", category: .renda),
            ], canRemember: false)
        case .partnerPix:
            return partner(t, store)
        case .split(let n):
            return Ask(title: "Foi uma vaquinha?", detail: "Chegaram \(n) Pix de \(BRL.format(v)) em \(t.day.long).", shown: v * n, options: [
                Option(title: "Sim, só passou por mim", detail: "Não conta como renda nem como gasto", primary: true, toast: "Fora da renda", category: .proprias),
                Option(title: "Não, é renda minha", detail: "Soma na renda do mês", toast: "Entrou como renda", category: .renda),
            ], canRemember: false)
        case .incoming:
            return Ask(title: "O que é esse dinheiro?", detail: "Não bate com nenhuma das suas entradas.", shown: v, options: [
                Option(title: "É renda", detail: "Soma na renda do mês", primary: true, toast: "Entrou como renda", category: .renda),
                Option(title: "Não é renda", detail: "Empréstimo, devolução ou dinheiro seu", toast: "Fora da renda", category: .proprias),
            ])
        case .outgoing, nil:
            let near = store.data.bills.filter { abs($0.amount.cents - v.cents) * 100 <= $0.amount.cents * 10 }.prefix(2)
            return Ask(title: "Foi com o quê?", detail: "Escolha uma categoria. Eu lembro dela da próxima vez.", shown: v,
                       options: near.map { Option(title: "É a conta \($0.name)", detail: "O valor é parecido: \(BRL.format($0.amount))", toast: "\($0.name): pago", billId: $0.id) },
                       categories: true)
        }
    }

    /// Pix para o par: o palpite é a conta de valor mais próximo.
    @MainActor
    private static func partner(_ t: Tx, _ store: AppStore) -> Ask {
        let v = t.amount.magnitude, d = store.data, name = store.partnerName
        var ranked: [(Option, Int)] = []
        if let b = d.bills.first(where: { $0.id == d.partner?.allowanceBillId }) {
            ranked.append((Option(title: "Mesada", detail: "Combinado: \(BRL.rounded(b.amount))", toast: "Pix marcado como mesada", label: .mesada), abs(b.amount.cents - v.cents)))
        }
        for c in d.cards {
            let b = d.bills.first { $0.cardId == c.id }
            ranked.append((Option(title: "Fatura \(c.name)", detail: b.map { "Previsto: \(BRL.rounded($0.amount)). O gasto é cada compra" } ?? "O gasto é cada compra",
                                  toast: "Pix marcado como fatura \(c.name)", label: .fatura(cardId: c.id)), b.map { abs($0.amount.cents - v.cents) } ?? Int.max))
        }
        ranked.sort { $0.1 < $1.1 }
        var options = ranked.map(\.0)
        let house = Option(title: "Gasto da casa", detail: "Mercado, farmácia, o que for dos dois", toast: "Pix marcado como casa", label: .casa)
        let sure = ranked.first.map { $0.1 != Int.max && $0.1 * 100 <= v.cents * 12 } ?? false
        options.insert(house, at: sure ? 1 : 0)
        options[0].primary = true
        return Ask(title: "Esse Pix pra \(name) foi pra quê?", detail: sure ? "O valor está perto de \(options[0].title.lowercased())." : "O valor não bate com a mesada nem com uma fatura.",
                   shown: v, options: options)
    }
}

struct CategoryChips: View {
    var selected: Cat?
    var pick: (Cat) -> Void
    var body: some View {
        Flow {
            ForEach(Cat.choices) { c in Chip(title: c.name, on: c == selected) { pick(c) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Finished: View {
    var answered: Int
    var plan: () -> Void
    var home: () -> Void
    @Environment(AppStore.self) private var store
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
                .symbolEffect(.bounce, value: shown)
                .frame(width: 76, height: 76)
                .background(Tone.petrol, in: Circle())
                .scaleEffect(shown ? 1 : 0.4)
                .opacity(shown ? 1 : 0)
            Text("Tudo bate com o banco").font(.display(38)).tracking(-1).foregroundStyle(Tone.ink).padding(.top, 24)
                .accessibilityAddTraits(.isHeader)
            Text("Agora dá pra planejar \(store.engine.next.name) em cima do que você gasta de verdade.")
                .font(.body(17)).foregroundStyle(Tone.soft).lineSpacing(3).padding(.top, 12)
            Spacer()
            Button(store.data.plans[store.engine.next.key]?.done == true ? "Rever \(store.engine.next.name)" : "Preparar \(store.engine.next.name)", action: plan).buttonStyle(.big())
            Button("Voltar pra Hoje", action: home).buttonStyle(.big(.plain, height: 48)).padding(.top, 6)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.55).delay(0.15)) { shown = true } }
        .sensoryFeedback(.success, trigger: shown)
    }
}
