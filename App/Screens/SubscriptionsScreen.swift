import LastroKit
import SwiftUI

/// O calendário de parede com tudo o que cobra sozinho.
struct SubscriptionsScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.openSheet) private var openSheet
    /// Chave do mês aberto. Vazio é o atual.
    @State private var key: String?
    @State private var byValue = false
    @State private var working: String?

    private var e: Engine { store.engine }

    var body: some View {
        Page("Assinaturas") {
            if let s = e.subscriptions {
                content(s)
            } else {
                Lead("Ainda não achei nenhuma. Os recibos do seu e-mail trazem quase todas de uma vez.")
                VStack(spacing: 12) {
                    Button("Trazer do e-mail") { router.go(.fontes) }.buttonStyle(.big())
                    Button("Anotar à mão") { openSheet(.novaAssinatura) }.buttonStyle(.big(.quiet))
                }
                .padding(20)
            }
        }
        .refreshable { await store.sync(manual: true) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Adicionar assinatura", systemImage: "plus") { openSheet(.novaAssinatura) } }
        }
    }

    @ViewBuilder
    private func content(_ s: Subscriptions) -> some View {
        let at = s.months.firstIndex { $0.key == key } ?? s.now, m = s.months[at]
        VStack(spacing: 2) {
            HeroMoney(value: m.total, size: 56, ink: Tone.ink, faded: Tone.field)
            Text(m.label).font(.body(16, .semibold)).foregroundStyle(Tone.muted).contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 24)
        WallCalendar(subs: s, today: e.today, at: at) { key = s.months[$0].key } onPick: { list in
            openSheet(.assinatura(ids: list.map(\.sub), day: list.first?.day))
        }
        .padding(.horizontal, 16)
        monthList(s, m)
        Block(top: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(BRL.rounded(s.perMonth)) por mês, \(BRL.rounded(s.perYear)) por ano").font(.display(22)).foregroundStyle(.white)
                if let text = s.limitText { Text(text).font(.body(15)).foregroundStyle(Tone.onDark).lineSpacing(3) }
                if s.unknown > 0 {
                    Text(s.unknown == 1 ? "Falta somar 1 em dólar, que ainda não tem cotação." : "Falta somar \(s.unknown) em dólar, que ainda não têm cotação.").font(.body(15)).foregroundStyle(Tone.onDark)
                }
            }
            .monospacedDigit()
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tone.petrol, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        if !s.failed.isEmpty {
            Block("Cobrança recusada", note: "Tentaram cobrar e o cartão não passou. Se não usa mais, é a hora de cancelar.") {
                card { ForEach(s.failed) { f in if let x = s[f.sub] { failed(f, x) } } }
            }
        }
        if !s.yearly.isEmpty {
            Block("Uma vez por ano") {
                card {
                    ForEach(s.yearly.compactMap { s[$0] }) { x in
                        row(x, x.next.map { "\($0.long) de \($0.year)" } ?? "", x.price(x.amount), nil) { openSheet(.assinatura(ids: [x.id], day: nil)) }
                    }
                }
            }
        }
        Block(top: 24) {
            NavRow(title: "De onde vêm as assinaturas", sub: "Falta alguma? Veja como trazer", symbol: "envelope.open") { router.go(.fontes) }
        }
    }

    private func monthList(_ s: Subscriptions, _ m: Subscriptions.Month) -> some View {
        let past = m.key < s.months[s.now].key, charges = m.items.filter { $0.state == (past ? "cobrada" : "prevista") }
        let shown = byValue ? charges.sorted { ($0.amount ?? .zero) > ($1.amount ?? .zero) } : charges
        return Block(past ? "Cobradas" : "Próximas", link: charges.count > 1 ? (byValue ? "Por valor" : "Por data") : nil, action: { withAnimation(Motion.card) { byValue.toggle() } }) {
            if shown.isEmpty {
                Text(past ? "Nenhuma cobrança em \(m.name)." : "Nada mais sai em \(m.name).").font(.body(16)).foregroundStyle(Tone.soft)
            } else {
                card {
                    ForEach(shown) { c in
                        if let x = s[c.sub] {
                            row(x, c.day.near(e.today), x.price(c.amount), past ? nil : x.note) { openSheet(.assinatura(ids: [x.id], day: c.day)) }
                        }
                    }
                }
            }
        }
    }

    /// Linhas com fio em cima; a primeira esconde o dela debaixo da borda.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 14)
            .padding(.top, -1)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func row(_ x: Subscriptions.Service, _ sub: String, _ price: String, _ note: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Row(minHeight: 68) {
                ServiceMark(service: x)
                TwoLines(title: x.name, sub: sub)
                VStack(alignment: .trailing, spacing: 2) {
                    Amount(price)
                    if let note { Text(note).font(.body(13)).foregroundStyle(Tone.orangeText) }
                }
            }
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .combine)
    }

    private func failed(_ f: Subscriptions.Failure, _ x: Subscriptions.Service) -> some View {
        Row(minHeight: 68) {
            ServiceMark(service: x)
            TwoLines(title: x.name, sub: f.text)
            Button { change(f, x) } label: {
                Text(f.off ? "Desfazer" : "Não uso").font(.body(15, .bold)).foregroundStyle(Tone.ink)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(f.off ? Tone.tile : Tone.orange, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.press)
            .disabled(working == f.sub)
        }
    }

    private func change(_ f: Subscriptions.Failure, _ x: Subscriptions.Service) {
        working = f.sub
        Task {
            do {
                try await store.book(f.off ? .resume(f.sub) : .stop(f.sub), f.off ? "\(x.name) voltou" : "\(x.name) saiu da conta. Lembre de cancelar no serviço")
            } catch { store.say(error.localizedDescription) }
            working = nil
        }
    }
}

// MARK: - Calendário

/// Folhas presas numa espiral. Virar o mês enrola a folha pra cima, e voltar desenrola.
private struct WallCalendar: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var subs: Subscriptions
    var today: Day
    var at: Int
    var onTurn: (Int) -> Void
    var onPick: ([Subscriptions.Charge]) -> Void
    /// O mês de onde a folha está saindo.
    @State private var from: Int?
    @State private var turns = 0

    private let height: CGFloat = 434

    var body: some View {
        ZStack(alignment: .top) {
            sheetEdge(Color(hex: 0xCFDBD7), inset: 10, drop: 10)
            sheetEdge(Color(hex: 0xE4ECEA), inset: 5, drop: 5)
            if let from, from != at, subs.months.indices.contains(from) {
                // Indo pra frente, quem enrola é o mês antigo. Voltando, o novo desce por cima.
                let ahead = at > from
                leaf(ahead ? at : from, landing: false).transition(.identity)
                Turning(ahead: ahead, height: height) { leaf(ahead ? from : at, landing: false) } onDone: { self.from = nil }
                    .id(turns)
                    .transition(.identity)
            } else {
                leaf(at, landing: turns == 0 && !still).transition(.identity)
            }
            rings
        }
        .frame(height: height + 10, alignment: .top)
        .sensoryFeedback(.impact(weight: .light), trigger: turns)
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { g in
            let w = g.translation.width
            if abs(w) > 60, abs(w) > abs(g.translation.height) * 1.5 { turn(at + (w < 0 ? 1 : -1)) }
        })
    }

    private func turn(_ to: Int) {
        guard from == nil, to != at, subs.months.indices.contains(to) else { return }
        turns += 1
        if !still { from = at }
        withAnimation(Motion.number) { onTurn(to) }
    }

    private func sheetEdge(_ color: Color, inset: CGFloat, drop: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous).fill(color).frame(height: 40)
            .padding(.horizontal, inset).padding(.top, height - 40 + drop)
    }

    private var rings: some View {
        HStack(spacing: 0) {
            ForEach(0..<13, id: \.self) { i in
                if i > 0 { Spacer(minLength: 0) }
                ZStack(alignment: .bottom) {
                    Circle().fill(Color(hex: 0xCFDBD7)).frame(width: 9, height: 9)
                    Capsule().fill(LinearGradient(colors: [Tone.muted, Color(hex: 0xB9CAC5), Tone.muted], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 4, height: 22).padding(.bottom, 4)
                }
            }
        }
        .padding(.horizontal, 26)
        .offset(y: -9)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func leaf(_ i: Int, landing: Bool) -> some View {
        let m = subs.months[i], charges = m.byDay, rows = (m.first + m.days + 6) / 7, days = Array(charges.keys).sorted()
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(m.title).font(.display(20)).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                if i != subs.now {
                    Button { turn(subs.now) } label: {
                        Text("Hoje").font(.body(14, .bold)).foregroundStyle(Tone.ink).padding(.horizontal, 12).padding(.vertical, 5).background(Tone.tile, in: Capsule()).frame(minHeight: 44)
                    }
                    .buttonStyle(.press)
                }
                arrow("chevron.left", "Mês anterior", to: i - 1)
                arrow("chevron.right", "Próximo mês", to: i + 1)
            }
            .padding(.leading, 8)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { d in Text(["D", "S", "T", "Q", "Q", "S", "S"][d]).font(.body(13, .semibold)).foregroundStyle(Tone.muted).frame(maxWidth: .infinity) }
            }
            .padding(.top, 4).padding(.bottom, 6)
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { c in
                            dayCell(r * 7 + c - m.first + 1, of: m, charges, current: i == subs.now, order: landing ? days : nil).frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: rows > 5 ? 49 : 56)
                }
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit()
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(EdgeInsets(top: 26, leading: 10, bottom: 8, trailing: 10))
        .frame(height: height)
        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func dayCell(_ n: Int, of m: Subscriptions.Month, _ charges: [Int: [Subscriptions.Charge]], current: Bool, order: [Int]?) -> some View {
        let now = current && today.day == n
        if n < 1 || n > m.days {
            Color.clear
        } else if let list = charges[n] {
            ChargeCell(day: n, list: list, subs: subs, isToday: now, order: order?.firstIndex(of: n)) { onPick(list) }
        } else {
            Text("\(n)").font(.body(16, .semibold)).foregroundStyle(now ? .white : Tone.ink)
                .frame(width: 34, height: 34).background(now ? Tone.petrol : .clear, in: Circle())
        }
    }

    private func arrow(_ symbol: String, _ label: String, to: Int) -> some View {
        Button { turn(to) } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(Tone.ink).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .opacity(subs.months.indices.contains(to) ? 1 : 0.25)
        .disabled(!subs.months.indices.contains(to))
        .accessibilityLabel(label)
    }
}

/// A folha que enrola: um recorte que sobe, com o rolo de papel na ponta.
private struct Turning<Leaf: View>: View {
    var ahead: Bool
    var height: CGFloat
    var leaf: Leaf
    var onDone: () -> Void
    /// 0 é a folha inteira, 1 é a folha enrolada até em cima.
    @State private var up: CGFloat

    init(ahead: Bool, height: CGFloat, @ViewBuilder leaf: () -> Leaf, onDone: @escaping () -> Void) {
        self.ahead = ahead
        self.height = height
        self.leaf = leaf()
        self.onDone = onDone
        _up = State(initialValue: ahead ? 0 : 1)
    }

    var body: some View {
        ZStack(alignment: .top) {
            leaf.clipShape(Torn(up: up))
            GeometryReader { g in
                Capsule()
                    .fill(LinearGradient(stops: [.init(color: Color(hex: 0xC3D1CD), location: 0), .init(color: .white, location: 0.32), .init(color: Color(hex: 0xF4F8F6), location: 0.55), .init(color: Color(hex: 0xB4C5C0), location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: g.size.width + 28, height: 40)
                    .shadow(color: Tone.ink.opacity(0.3), radius: 13, y: 12)
                    .rotationEffect(.degrees(-2.8))
                    .position(x: g.size.width / 2, y: height * (1.03 - 1.12 * up))
                    .opacity(up > 0.95 ? 0 : 1)
            }
            .frame(height: height)
            .clipped()
        }
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: 0.8)) { up = ahead ? 1 : 0 } completion: { onDone() }
        }
    }
}

private struct Torn: Shape {
    var up: CGFloat
    var animatableData: CGFloat {
        get { up }
        set { up = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let left = r.height * (1.08 - 1.12 * up), right = r.height * (1.03 - 1.12 * up)
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: r.width, y: 0))
        p.addLine(to: CGPoint(x: r.width, y: max(0, right)))
        p.addLine(to: CGPoint(x: 0, y: max(0, left)))
        p.closeSubpath()
        return p
    }
}

/// Um dia com cobrança. Na primeira vez, o ícone cai no lugar.
private struct ChargeCell: View {
    var day: Int
    var list: [Subscriptions.Charge]
    var subs: Subscriptions
    var isToday: Bool
    /// A vez dela de cair. Vazio quando já está no lugar.
    var order: Int?
    var action: () -> Void
    @State private var landed = false

    private var failed: Bool { list.contains { $0.state == "recusada" } }
    private var done: Bool { !failed && list.allSatisfy { $0.state == "cobrada" } }

    var body: some View {
        let up = order != nil && !landed, n = Double(order ?? 0)
        Button(action: action) {
            ZStack {
                if list.count > 1, let second = subs[list[1].sub] {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(css: second.color)).frame(width: 34, height: 34)
                        .rotationEffect(.degrees(9)).offset(x: 4, y: -3).opacity(done ? 0.45 : 1)
                }
                if let first = subs[list[0].sub] {
                    ServiceMark(service: first, size: 36, text: list.count > 2 ? "\(list.count)" : nil).opacity(done ? 0.45 : 1)
                        .background(.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
            .frame(width: 46, height: 48)
            .overlay(alignment: .bottomTrailing) { badge }
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .scaleEffect(up ? 2.1 : 1)
        .rotationEffect(.degrees(up ? (n * 67).truncatingRemainder(dividingBy: 90) - 45 : 0))
        .offset(x: up ? (n * 97).truncatingRemainder(dividingBy: 300) - 150 : 0, y: up ? -160 - (n * 53).truncatingRemainder(dividingBy: 160) : 0)
        .opacity(up ? 0 : 1)
        .onAppear {
            guard order != nil, !landed else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78).delay(0.15 + n * 0.11)) { landed = true }
        }
        .accessibilityLabel("Dia \(day): \(list.map { "\(subs[$0.sub]?.name ?? ""), \($0.state)" }.joined(separator: "; "))")
    }

    private var badge: some View {
        HStack(spacing: 2) {
            if done { Image(systemName: "checkmark").font(.system(size: 8, weight: .black)).foregroundStyle(isToday ? .white : Tone.green) }
            if failed { Image(systemName: "xmark").font(.system(size: 8, weight: .black)) }
            Text("\(day)").font(.body(12, .bold))
        }
        .foregroundStyle(isToday && !failed ? .white : Tone.ink)
        .padding(.horizontal, 4)
        .frame(minWidth: 18, minHeight: 18)
        .background(failed ? Tone.orange : isToday ? Tone.petrol : .white, in: Capsule())
        .shadow(color: Tone.ink.opacity(0.3), radius: 2, y: 1)
    }
}

// MARK: - Folhas

struct SubscriptionSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var ids: [String]
    var day: Day?
    @State private var working = false
    @State private var problem: String?

    private var shown: [Subscriptions.Service] { store.engine.subscriptions.map { s in ids.compactMap { s[$0] } } ?? [] }

    var body: some View {
        SheetBody(shown.count == 1 ? shown[0].name : day?.near(store.engine.today) ?? "Assinaturas") {
            ForEach(shown) { detail($0) }
            if let problem { Text(problem).font(.body(15, .semibold)).foregroundStyle(Tone.red) }
        }
        .presentationDetents(shown.count > 1 ? [.large] : [.medium, .large])
    }

    private func charge(_ x: Subscriptions.Service) -> Subscriptions.Charge? {
        store.engine.subscriptions?.months.lazy.flatMap(\.items).first { $0.sub == x.id && $0.day == day }
    }

    private func detail(_ x: Subscriptions.Service) -> some View {
        let c = charge(x), when = c?.day ?? x.next, verb = c?.state == "cobrada" ? "Cobrada em" : c?.state == "recusada" ? "Recusada em" : "Sai em"
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ServiceMark(service: x, size: 52)
                TwoLines(title: x.name, sub: when.map { "\(verb) \($0.long)" } ?? "")
                Text(x.price(c.map(\.amount) ?? x.amount)).font(.display(22)).foregroundStyle(Tone.ink)
            }
            WhiteCard(padding: 14) {
                ForEach(x.facts) { f in
                    HStack(alignment: .firstTextBaseline) {
                        Text(f.name).font(.body(15)).foregroundStyle(Tone.muted)
                        Spacer(minLength: 12)
                        Text(f.value).font(.body(15, .semibold)).foregroundStyle(Tone.ink).multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
            Group {
                if let hand = x.hand {
                    Button("Apagar") { send(.delete(hand), "\(x.name): apagada") }.buttonStyle(.big(.danger))
                } else if x.state == "fora" {
                    Button("Voltei a usar") { send(.resume(x.id), "\(x.name) voltou") }.buttonStyle(.big(.quiet))
                } else if x.state != "parada" {
                    Button("Não uso mais") { send(.stop(x.id), "\(x.name) saiu da conta. Lembre de cancelar no serviço") }.buttonStyle(.big(.quiet))
                }
            }
            .disabled(working)
        }
        .monospacedDigit()
        .padding(.bottom, 8)
    }

    private func send(_ change: BookChange, _ message: String) {
        working = true
        problem = nil
        Task {
            do {
                try await store.book(change, message)
                dismiss()
            } catch { problem = error.localizedDescription }
            working = false
        }
    }
}

struct NewSubscriptionSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amount = ""
    @State private var day = ""
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        SheetBody("Nova assinatura") {
            Field(label: "Nome", text: $name, prompt: "Netflix")
            HStack(alignment: .top, spacing: 12) {
                Field(label: "Valor por mês", text: $amount, prompt: "0,00", keyboard: .decimalPad)
                Field(label: "Dia da cobrança", text: $day, prompt: "1 a 31", keyboard: .numberPad)
            }
            if let problem { Text(problem).font(.body(15, .semibold)).foregroundStyle(Tone.red) }
            Button("Adicionar") { save() }.buttonStyle(.big()).disabled(working)
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let m = BRL.parse(amount), m.cents > 0, let d = Int(day), (1...31).contains(d) else {
            problem = "Preencha o nome, o valor e um dia de 1 a 31."
            return
        }
        working = true
        problem = nil
        Task {
            do {
                try await store.book(.add(title, m, day: d), "\(title) entrou no calendário")
                dismiss()
            } catch { problem = error.localizedDescription }
            working = false
        }
    }
}

// MARK: - De onde vêm

struct SourcesScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSheet) private var openSheet

    var body: some View {
        let cards = store.engine.subscriptions?.cards ?? []
        Page("De onde vêm") {
            Lead("Quase todo serviço manda o recibo pro seu e-mail, mesmo quando o cartão é de outra pessoa.")
            Block("Recibos no seu e-mail", note: "O recibo traz o valor, a próxima data e o final do cartão. Um script na sua conta Google lê os recibos, e o Lastro não vê os e-mails.") {
                ForEach(cards) { c in
                    Row(minHeight: 52) {
                        Text("Final \(c.last4)").font(.body(16, .semibold)).foregroundStyle(Tone.ink)
                        Spacer(minLength: 12)
                        Text(c.text).font(.body(15)).foregroundStyle(Tone.muted).multilineTextAlignment(.trailing)
                    }
                }
                Tip("Pra ligar, abra a versão web no computador, em **Faturas e recibos por e-mail**. São uns cinco minutos, uma vez só.").padding(.top, cards.isEmpty ? 0 : 14)
            }
            Block("Cartões de outra pessoa", note: "O Pluggy aceita um CPF por conta. Quem é dono do cartão cria a conta dele no Meu Pluggy, conecta os bancos e gera as chaves. Elas entram pela versão web, em Bancos e regras. O Lastro lê só os cartões, nunca a conta nem o saldo.") {}
            Block("Sem ligar nada") {
                NavRow(title: "Anotar à mão", sub: "Nome, valor e dia", symbol: "plus") { openSheet(.novaAssinatura) }
            }
        }
    }
}
