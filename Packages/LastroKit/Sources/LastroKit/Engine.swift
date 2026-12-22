import Foundation

/// Um mês do Lastro: começa quando o salário principal cai e vai até a véspera do próximo.
public struct Cycle: Hashable, Sendable, Identifiable {
    public let start: Day
    public let end: Day
    /// Chave estável, "2027-01": o mês em que cai a maior parte dos dias.
    public let key: String
    public let year: Int
    public let month: Int
    /// O salário já caiu de verdade, ou é só a previsão.
    public let received: Bool

    public var id: String { key }
    public var name: String { Day.months[month - 1] }
    public var title: String { name.prefix(1).uppercased() + name.dropFirst() }
    public var length: Int { start.days(until: end) + 1 }
    public func contains(_ d: Day) -> Bool { d >= start && d <= end }
}

/// Entrega às telas as contas que vieram do servidor. Não calcula: procura em `Reading`.
public struct Engine: Sendable {
    public let data: AppData
    public let reading: Reading
    public let cycles: [Cycle]
    private let byId: [String: Transaction]

    public init(_ data: AppData, reading: Reading) {
        self.data = data
        self.reading = reading
        cycles = reading.cycles.map { Cycle(start: $0.start, end: $0.end, key: $0.key, year: $0.year, month: min(max($0.month, 1), 12), received: $0.received) }
        byId = Dictionary(data.transactions.map { ($0.id, $0) }) { a, _ in a }
    }

    public init(blank today: Day) { self.init(AppData(), reading: .blank(today)) }

    /// Os mesmos números com os dados já mudados na tela, enquanto o servidor refaz a conta.
    public func with(_ data: AppData) -> Engine { Engine(data, reading: reading) }

    private func find(_ ids: [String]) -> [Transaction] { ids.compactMap { byId[$0] } }
    private func cycle(key: String) -> Cycle? { cycles.first { $0.key == key } }
    private func bill(_ b: Bill, _ c: Cycle) -> Reading.BillMonth? { reading.months[c.key]?.bills[b.id] }
    private func income(_ i: Income, _ c: Cycle) -> Reading.IncomeMonth? { reading.months[c.key]?.incomes[i.id] }

    // MARK: Meses

    public var today: Day { reading.today }
    public var current: Cycle { cycle(0) }
    public var next: Cycle { cycle(1) }
    public func cycle(_ offset: Int) -> Cycle { cycles[min(max(reading.now + offset, 0), cycles.count - 1)] }
    public var daysToNext: Int { reading.daysToNext }
    /// Meses passados que têm lançamentos, do mais velho para o mais novo, e o atual.
    public var withData: [Cycle] { reading.withData.compactMap(cycle(key:)) }

    // MARK: Lançamentos

    public func transactions(in c: Cycle) -> [Transaction] { data.transactions.filter { c.contains($0.day) } }
    public func spent(_ k: Category, in c: Cycle) -> Money { reading.months[c.key]?.spent[k.rawValue] ?? .zero }
    public func flexSpent(in c: Cycle) -> Money { reading.months[c.key]?.flexSpent ?? .zero }
    public func average(_ k: Category) -> Money { reading.averages[k.rawValue] ?? .zero }
    public var flexAverage: Money { reading.flexAverage }
    /// Perguntas em aberto, da maior para a menor. A que acabou de ser respondida some na hora.
    public var questions: [Transaction] { find(reading.questions).filter { !$0.ignored && !answered($0) } }
    public var understood: Int { reading.understood }
    /// Pergunta de um tipo que este app não conhece chega vazia, e a tela oferece as categorias.
    private func answered(_ t: Transaction) -> Bool { t.question == nil && t.edited }

    // MARK: Saldo

    public var balance: Money { reading.balance }
    public func balances(in c: Cycle) -> [Money] { reading.months[c.key]?.balances ?? [] }

    // MARK: Contas fixas

    public enum BillState: Equatable, Sendable { case paid(Money, Day?), skipped, open }

    public func state(of b: Bill, in c: Cycle) -> BillState {
        guard let m = bill(b, c) else { return .open }
        // O que a pessoa acabou de marcar aparece na hora. Pagamento que o banco mostrou só o servidor desfaz.
        if m.day == nil {
            switch b.marks[c.key] {
            case .paid?: return .paid(m.paid ?? m.amount, nil)
            case .skipped?: return .skipped
            case nil: return .open
            }
        }
        return switch m.state {
        case "paid": .paid(m.paid ?? m.amount, m.day)
        case "skipped": .skipped
        default: .open
        }
    }

    /// Contas do mês passado que ainda estão em aberto.
    public var carried: (cycle: Cycle, bills: [Bill])? {
        guard let old = reading.carried, let c = cycle(key: old.cycle) else { return nil }
        let list = data.bills.filter { old.bills.contains($0.id) }
        return list.isEmpty ? nil : (c, list)
    }

    /// O mês em que a conta precisa de atenção: o passado, se ela ficou em aberto, ou o atual.
    public func pending(_ b: Bill) -> Cycle { reading.pending[b.id].flatMap(cycle(key:)) ?? current }
    /// As contas do mês. Uma dívida em parcelas some no mês em que não vence nada.
    public func bills(in c: Cycle) -> [Bill] { data.bills.filter { bill($0, c)?.listed ?? true } }
    public func open(in c: Cycle) -> [Bill] { bills(in: c).filter { state(of: $0, in: c) == .open } }
    /// Quem paga a conta naquele mês, já contando troca de emprego.
    public func payer(of b: Bill, in c: Cycle) -> Income? {
        guard let m = bill(b, c) else { return data.incomes.first { $0.id == b.incomeId } }
        return data.incomes.first { $0.id == m.payer }
    }
    public func amount(of b: Bill, in c: Cycle) -> Money { bill(b, c)?.amount ?? b.amount }
    /// O que já saiu para esta conta da última vez.
    public func lastPaid(_ b: Bill) -> (Money, Cycle)? { reading.lastPaid[b.id].flatMap { p in cycle(key: p.cycle).map { (p.amount, $0) } } }
    /// Contas em que o banco mostrou mais do que o combinado.
    public var raised: [(bill: Bill, paid: Money, cycle: Cycle)] {
        reading.raised.compactMap { r in
            guard let b = data.bills.first(where: { $0.id == r.billId }), let c = cycle(key: r.cycle), b.amount < r.amount else { return nil }
            return (b, r.amount, c)
        }
    }

    // MARK: Pagar

    public struct Payment: Identifiable, Equatable, Sendable {
        public var bill: Bill
        public var cycle: Cycle
        public var amount: Money
        public var note: String
        /// Tem um código que dá para copiar.
        public var ready: Bool
        /// Espera a fatura chegar por e-mail.
        public var waits: Bool
        /// O texto para colar no banco.
        public var code: String?
        public var isBoleto: Bool
        /// O código já leva o valor. Mudou o valor, o servidor precisa fazer outro.
        public var withAmount: Bool
        public var id: String { "\(bill.id)|\(cycle.key)" }
    }

    public struct PayLater: Identifiable, Equatable, Sendable {
        public var income: Income
        public var day: Day
        public var list: [Payment]
        public var id: String { income.id }
    }

    public struct Settled: Identifiable, Equatable, Sendable {
        public var bill: Bill
        public var amount: Money
        public var transactionId: String?
        public var note: String
        public var id: String { bill.id }
    }

    public var payNow: [Payment] { payments(reading.pay?.now) }
    public var payWaiting: [Payment] { payments(reading.pay?.waiting) }
    /// As do próximo salário, para guardar o Pix antes.
    public var paySoon: [Payment] { payments(reading.pay?.soon) }
    public var payLater: [PayLater] {
        (reading.pay?.later ?? []).compactMap { g in
            let list = payments(g.list)
            guard !list.isEmpty, let i = data.incomes.first(where: { $0.id == g.income }) else { return nil }
            return PayLater(income: i, day: g.day, list: list)
        }
    }
    /// As que o servidor já viu pagas e as que a pessoa acabou de marcar.
    public var settled: [Settled] {
        guard let p = reading.pay else { return [] }
        let done = p.paid.compactMap { x in find(bill: x.bill).map { Settled(bill: $0, amount: x.amount, transactionId: x.transaction, note: x.note) } }
        let marked = (p.now + p.waiting + p.later.flatMap(\.list)).filter { $0.month == current.key }.compactMap { x -> Settled? in
            guard let b = find(bill: x.bill), b.marks[x.month] == .paid, !done.contains(where: { $0.id == b.id }) else { return nil }
            return Settled(bill: b, amount: x.amount, transactionId: nil, note: "Você marcou como paga")
        }
        return done + marked
    }
    /// Faturas que chegaram por e-mail e ninguém disse de que conta são.
    public var looseInvoices: Int { reading.pay?.loose ?? 0 }
    /// O código da conta no mês em que ela precisa de atenção.
    public func payment(for b: Bill) -> Payment? {
        let key = pending(b).key
        return (payNow + payWaiting + payLater.flatMap(\.list) + paySoon).first { $0.bill.id == b.id && $0.cycle.key == key }
    }

    private func find(bill id: String) -> Bill? { data.bills.first { $0.id == id } }
    private func payments(_ list: [Reading.Pay.Item]?) -> [Payment] {
        (list ?? []).compactMap { x in
            guard let b = find(bill: x.bill), let c = cycle(key: x.month), state(of: b, in: c) == .open else { return nil }
            return Payment(bill: b, cycle: c, amount: x.amount, note: x.note, ready: x.ready, waits: x.waits, code: x.code, isBoleto: x.kind == "boleto", withAmount: x.withAmount)
        }
    }

    // MARK: Entradas

    /// Entrada que varia só conta depois que cai.
    public func amount(of i: Income, in c: Cycle) -> Money { income(i, c)?.amount ?? .zero }
    public func received(_ i: Income, in c: Cycle) -> Money { income(i, c)?.received ?? .zero }
    public func income(in c: Cycle) -> Money { reading.months[c.key]?.income ?? .zero }
    public func received(in c: Cycle) -> Money { reading.months[c.key]?.received ?? .zero }

    /// Quando a entrada cai dentro do mês. Olha pela regra, para valer também numa entrada que ainda não foi salva.
    public func payday(of i: Income, in c: Cycle) -> Day { reading.paydays[i.rule.key]?[c.key] ?? income(i, c)?.payday ?? c.start }

    /// O valor mais recente, quando os dois últimos recebimentos vieram diferentes do plano, para o mesmo lado.
    public func drift(of i: Income) -> Money? { reading.drift[i.id] }

    /// O próximo recebimento desta entrada, ou o que acabou de vencer e ainda não caiu.
    public func due(_ i: Income) -> (cycle: Cycle, amount: Money, gap: Int) {
        guard let d = reading.due[i.id] else { return (next, i.amount, Int.max) }
        return (cycle(key: d.cycle) ?? next, d.amount, d.gap)
    }

    public struct Sender: Identifiable, Equatable, Sendable {
        public var pattern: String
        public var list: [Transaction]
        public var total: Money
        public var id: String { pattern }
    }

    /// Quem já mandou dinheiro mais de uma vez e ainda não é uma entrada.
    public var unclaimed: [Sender] { reading.unclaimed.map { Sender(pattern: $0.pattern, list: find($0.list), total: $0.total) } }

    // MARK: Dívida em parcelas

    public struct Tab: Equatable, Sendable {
        public struct Line: Identifiable, Equatable, Sendable {
            public var item: Bill.Item
            public var done: Int
            public var left: Money
            /// O mês da última parcela.
            public var end: String?
            public var id: String { item.id }
        }
        public struct Month: Identifiable, Equatable, Sendable, Decodable {
            public var key: String
            public var amount: Money
            public var id: String { key }
        }
        public var items: [Line]
        /// O que o banco mostrou que já foi mandado.
        public var sent: [Transaction]
        public var total: Money
        public var left: Money
        public var end: String?
        /// O próximo mês a pagar.
        public var from: String
        public var months: [Month]
        /// O que foi mandado a mais (ou a menos) do que as parcelas pediam.
        public var difference: Money
        /// Quanto vence no próximo mês a pagar.
        public var due: Money { months.first?.amount ?? .zero }
    }

    /// O que já foi mandado e o que falta de uma dívida em parcelas.
    public func tab(of b: Bill) -> Tab {
        guard let t = reading.tabs[b.id] else { return Tab(items: [], sent: [], total: .zero, left: .zero, end: nil, from: next.key, months: [], difference: .zero) }
        let lines = t.items.compactMap { l in b.items?.first { $0.id == l.id }.map { Tab.Line(item: $0, done: l.done, left: l.left, end: l.end) } }
        return Tab(items: lines, sent: find(t.sent), total: t.total, left: t.left, end: t.end, from: t.from, months: t.months, difference: t.difference)
    }

    // MARK: Previsão e limites

    public struct Forecast: Decodable, Equatable, Sendable {
        public var income = Money.zero
        public var bills = Money.zero
        public var limits = Money.zero
        public var extras = Money.zero
        public var left = Money.zero
    }

    public func forecast(_ c: Cycle) -> Forecast { reading.months[c.key]?.forecast ?? Forecast() }
    public var limitsTotal: Money { reading.limitsTotal }
    public var limitsActive: Bool { reading.limitsActive }
    /// Limites que somam esta porcentagem da média.
    public func suggested(_ percent: Int) -> [String: Money] { reading.suggested["\(percent)"] ?? [:] }
    /// Uma frase sobre o mês depois do próximo, que não tem os extras.
    public var nextMonthsText: String { reading.nextMonthsText }

    // MARK: Pode gastar hoje

    public struct Safe: Decodable, Equatable, Sendable {
        public enum Reason: String, Equatable, Sendable, Decodable {
            case balance, limit, over, empty
            public init(from d: Decoder) throws { self = Reason(rawValue: try d.singleValueContainer().decode(String.self)) ?? .balance }
        }
        public var perDay: Money
        public var reason: Reason
        public var openBills: Money
    }

    /// O menor entre o que a conta aguenta e o que os limites deixam.
    public var safe: Safe { reading.safe }

    // MARK: Categorias

    public struct CategoryLine: Identifiable, Equatable, Sendable, Decodable {
        public var category: Category
        public var spent: Money
        /// O limite do mês, ou a média quando não há limite valendo.
        public var reference: Money
        public var isLimit: Bool
        public var over: Money
        public var progress: Double
        public var id: String { category.rawValue }
    }

    public func lines(in c: Cycle) -> [CategoryLine] { reading.months[c.key]?.lines ?? [] }

    // MARK: Casal

    public func partnerPix(in c: Cycle) -> [Transaction] { find(reading.months[c.key]?.pix ?? []) }
    public func partnerSent(_ label: PixLabel, in c: Cycle) -> Money { reading.months[c.key]?.sent[label.key] ?? .zero }

    // MARK: Cartões

    public struct Invoice: Equatable, Sendable {
        public var closes: Day
        public var due: Day
        public var purchases: [Transaction]
        public var total: Money
    }

    /// A fatura aberta: do dia seguinte ao último fechamento até o próximo.
    public func invoice(of card: Card) -> Invoice? {
        reading.invoices[card.id].map { Invoice(closes: $0.closes, due: $0.due, purchases: find($0.purchases), total: $0.total) }
    }

    /// Parcelas já assumidas nos próximos meses. O primeiro valor é o da fatura aberta.
    public func committed(of card: Card) -> [Money] { reading.invoices[card.id]?.committed ?? [] }

    /// Cartões que o Meu Pluggy trouxe e que ainda não têm dono no app.
    public var unlinkedCards: [BankAccount] { data.accounts.filter { a in reading.unlinked.contains(a.id) && !data.cards.contains { $0.accountId == a.id } } }

    // MARK: Posso comprar?

    public struct Purchase: Equatable, Sendable {
        public enum Verdict: String, Equatable, Sendable { case fits, tight, no }
        public struct Month: Identifiable, Equatable, Sendable {
            public var cycle: Cycle
            public var without: Money
            public var with: Money
            public var id: String { cycle.key }
            public init(cycle: Cycle, without: Money, with: Money) {
                self.cycle = cycle
                self.without = without
                self.with = with
            }
        }
        public var verdict: Verdict
        public var months: [Month]
        public var installment: Money
    }

    /// A resposta do servidor para "Posso comprar?", com os meses desta leitura.
    public func purchase(_ a: PurchaseAnswer) -> Purchase? {
        let months = a.months.compactMap { m in cycle(key: m.cycle).map { Purchase.Month(cycle: $0, without: m.without, with: m.with) } }
        guard let v = Purchase.Verdict(rawValue: a.verdict), !months.isEmpty else { return nil }
        return Purchase(verdict: v, months: months, installment: a.installment)
    }

    // MARK: Alertas e conselhos

    public var alerts: [Alert] { reading.alerts }

    public var advice: [Advice] {
        reading.advice.map { t in
            let c = t.category.flatMap(Category.init(rawValue:))
            let kind: Advice.Kind = switch t.kind {
            case "dayToDay": .dayToDay
            case "installments": .installments
            case "unlabeled": .unlabeled
            case "freed": .freed
            case "outside": .outside(partner: t.partner == true)
            case "topCategory": c.map { .topCategory($0, limit: t.limit ?? .zero) } ?? .other
            case "overLimit": c.map { .overLimit($0) } ?? .other
            case "oneOff": t.incomeId.map { .oneOff(incomeId: $0) } ?? .other
            case "billAmount": if let id = t.billId, let v = t.amount { .billAmount(billId: id, amount: v) } else { .other }
            case "dry": .dry((t.dry ?? []).compactMap { d in cycle(key: d.cycle).map { .init(cycle: $0, days: d.days) } })
            case "gap": .gap(reserve: t.reserve, limits: t.limits.map { l in
                Dictionary(uniqueKeysWithValues: l.compactMap { k, v in Category(rawValue: k).map { ($0, v) } })
            })
            default: .other
            }
            return Advice(kind: kind, title: t.title, body: t.body)
        }
    }
}

/// Algo com prazo. Some quando a pessoa resolve.
public struct Alert: Identifiable, Equatable, Sendable, Decodable {
    public enum Kind: String, Sendable, Decodable {
        case late, short, due, pace, other
        public init(from d: Decoder) throws { self = Kind(rawValue: try d.singleValueContainer().decode(String.self)) ?? .other }
    }
    public var kind: Kind
    public var id: String
    public var title: String
    public var body: String
    public var billId: String?
    /// O mês da conta, para marcar como paga no lugar certo.
    public var month: String?
    public var category: Category?
}

/// Uma sugestão com o número que a sustenta e um lugar para agir.
public struct Advice: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case dayToDay, topCategory(Category, limit: Money), oneOff(incomeId: String), dry([Dry]), installments, unlabeled, overLimit(Category)
        /// Um mês à frente que não fecha: quanto guardar do próximo e os limites que cabem.
        case gap(reserve: Money?, limits: [Category: Money]?)
        case billAmount(billId: String, amount: Money)
        case freed
        /// Dinheiro que sai sem estar em conta nem limite.
        case outside(partner: Bool)
        /// Um conselho novo do servidor, que este app mostra sem botão.
        case other
    }
    public struct Dry: Equatable, Sendable {
        public var cycle: Cycle
        public var days: Int
    }
    public var kind: Kind
    public var title: String
    public var body: String
    public var id: String { title }
}
