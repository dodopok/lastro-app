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

/// Todas as contas do app, feitas na hora a partir dos dados. Não guarda nada.
public struct Engine: Sendable {
    public let data: AppData
    public let today: Day
    public let cycles: [Cycle]
    private let currentIndex: Int
    /// Lançamentos de cada mês, separados uma vez só.
    private let byCycle: [String: [Transaction]]

    public init(_ data: AppData, today: Day) {
        self.data = data
        self.today = today
        let c = Engine.makeCycles(data, today: today)
        cycles = c
        currentIndex = c.lastIndex { $0.start <= today } ?? 0
        var groups: [String: [Transaction]] = [:]
        var last: Cycle?
        for t in data.transactions {
            // A lista vem em ordem, então quase sempre é o mesmo mês do anterior.
            if last?.contains(t.day) != true { last = c.first { $0.contains(t.day) } }
            if let k = last?.key { groups[k, default: []].append(t) }
        }
        byCycle = groups
    }

    // MARK: Meses

    public var current: Cycle { cycles[currentIndex] }
    public var next: Cycle { cycle(1) }
    public func cycle(_ offset: Int) -> Cycle { cycles[min(max(currentIndex + offset, 0), cycles.count - 1)] }
    public var daysToNext: Int { max(1, today.days(until: next.start)) }

    /// Meses passados que têm lançamentos, do mais velho para o mais novo, e o atual.
    public var withData: [Cycle] {
        cycles[...currentIndex].filter { c in c == current || byCycle[c.key] != nil }
    }

    static func makeCycles(_ data: AppData, today: Day) -> [Cycle] {
        let anchor = data.incomes.first { $0.id == data.settings.anchorIncomeId } ?? data.incomes.first
        let rule = anchor?.rule ?? .day(1)
        let received = data.transactions.filter { $0.incomeId != nil && $0.incomeId == anchor?.id && !$0.ignored }.map(\.day)
        // De 14 meses atrás a 14 meses à frente.
        var starts: [(Day, Bool)] = []
        for offset in -14...14 {
            let base = Day(today.year, today.month, 1).adding(months: offset)
            let predicted = rule.date(year: base.year, month: base.month)
            if let real = received.filter({ abs($0.days(until: predicted)) <= 9 }).min(by: {
                abs($0.days(until: predicted)) < abs($1.days(until: predicted))
            }) {
                starts.append((real, true))
            } else if predicted <= today, today.days(until: predicted) > -4, !received.isEmpty {
                // Atrasou: o mês só vira quando o dinheiro cai, com até 3 dias de tolerância.
                starts.append((today.adding(days: 1), false))
            } else {
                starts.append((predicted, false))
            }
        }
        return zip(starts, starts.dropFirst()).compactMap { a, b in
            guard a.0 < b.0 else { return nil }
            let end = b.0.adding(days: -1)
            let mid = a.0.adding(days: a.0.days(until: end) / 2)
            return Cycle(start: a.0, end: end, key: "\(mid.year)-\(Day.pad(mid.month))", year: mid.year, month: mid.month, received: a.1)
        }
    }

    // MARK: Lançamentos

    public func transactions(in c: Cycle) -> [Transaction] { byCycle[c.key] ?? [] }

    public func spent(_ category: Category, in c: Cycle) -> Money {
        transactions(in: c).filter { $0.counts && $0.category == category }.sum(\.spent)
    }

    public func flexSpent(in c: Cycle) -> Money { Category.flexible.sum { spent($0, in: c) } }

    /// Média dos últimos três meses fechados. Sem mês fechado, usa o atual.
    public func average(_ category: Category) -> Money {
        let base = averageBase
        return base.isEmpty ? .zero : base.sum { spent(category, in: $0) }.divided(by: base.count)
    }

    public var averageBase: [Cycle] {
        let closed = Array(withData.filter { $0 != current }.suffix(3))
        // O primeiro mês com dados pode ter vindo pela metade.
        let first = data.transactions.map(\.day).min()
        let whole = closed.filter { c in first.map { $0 <= c.start.adding(days: 2) } ?? false }
        let elapsed = current.start.days(until: today) * 100 / max(current.length, 1)
        var base = whole.isEmpty ? closed : whole
        if base.count < 3, elapsed >= 70 { base.append(current) }
        return base.isEmpty ? [current] : base
    }

    public var flexAverage: Money { Category.flexible.sum(average) }

    // MARK: Saldo

    /// Saldo das contas, com os avisos que chegaram depois da última leitura do banco.
    public var balance: Money {
        let accounts = data.accounts.filter { $0.kind == .conta }
        let read = accounts.map(\.balanceAt).max()
        let after = data.transactions.filter { t in
            // Gasto em dinheiro sai da carteira, não da conta.
            guard t.cardId == nil, !t.ignored, t.source == .aviso else { return false }
            return read.map { t.createdAt > $0 } ?? true
        }
        return accounts.sum(\.balance) + after.sum(\.amount)
    }

    /// Saldo no fim de cada dia do mês, contado de trás para a frente.
    public func balances(in c: Cycle) -> [Money] {
        let account = data.transactions.filter { $0.cardId == nil && $0.source != .manual }
        let byDay = Dictionary(grouping: account, by: \.day).mapValues { $0.sum(\.amount) }
        var value = balance, out: [Money] = []
        var d = max(today, c.end)
        while d >= c.start {
            if d <= today {
                if c.contains(d) { out.append(value) }
                value -= byDay[d] ?? .zero
            }
            d = d.adding(days: -1)
        }
        return out.reversed()
    }

    /// Dias entre o salário cair e a conta ficar com menos de R$ 100.
    public func daysUntilDry(in c: Cycle) -> Int? {
        balances(in: c).firstIndex { $0.cents < 10_000 }
    }

    // MARK: Contas fixas

    public enum BillState: Equatable, Sendable { case paid(Money, Day?), skipped, open }

    public func state(of b: Bill, in c: Cycle) -> BillState {
        let paid = transactions(in: c).filter { $0.billId == b.id && !$0.ignored && $0.isOut }
        if !paid.isEmpty { return .paid(paid.sum(\.spent), paid.map(\.day).max()) }
        switch b.marks[c.key] {
        case .paid: return .paid(b.amount, nil)
        case .skipped: return .skipped
        case nil: return .open
        }
    }

    public func open(in c: Cycle) -> [Bill] { data.bills.filter { state(of: $0, in: c) == .open } }
    public var billsTotal: Money { data.bills.sum(\.amount) }

    /// O valor da conta no mês, já com o desconto da mesada.
    public func amount(of b: Bill, in c: Cycle) -> Money {
        guard let p = data.partner, p.discountOverflow, b.id == p.allowanceBillId, c == next else { return b.amount }
        return max(.zero, b.amount - allowanceOverflow(in: current))
    }

    /// O que já saiu para esta conta da última vez.
    public func lastPaid(_ b: Bill) -> (Money, Cycle)? {
        for c in withData.reversed() {
            if case .paid(let m, let day) = state(of: b, in: c), day != nil { return (m, c) }
        }
        return nil
    }

    // MARK: Entradas

    public func amount(of i: Income, in c: Cycle) -> Money { i.amount + (i.extras[c.key]?.amount ?? .zero) }

    public func income(in c: Cycle) -> Money { data.incomes.filter(\.enabled).sum { amount(of: $0, in: c) } }

    /// Quando a entrada cai dentro do mês. A do salário principal é o próprio começo.
    public func payday(of i: Income, in c: Cycle) -> Day {
        for m in [Day(c.start.year, c.start.month, 1), Day(c.start.year, c.start.month, 1).adding(months: 1)] {
            let d = i.rule.date(year: m.year, month: m.month)
            if c.contains(d) { return d }
        }
        return c.start
    }

    public func received(_ i: Income, in c: Cycle) -> Money {
        transactions(in: c).filter { $0.incomeId == i.id && !$0.ignored }.sum(\.amount)
    }

    public func received(in c: Cycle) -> Money {
        transactions(in: c).filter { $0.counts && $0.category == .renda && $0.incomeId != nil }.sum(\.amount)
    }

    // MARK: Previsão

    public struct Forecast: Equatable, Sendable {
        public var income: Money
        public var bills: Money
        public var limits: Money
        public var extras: Money
        public var left: Money { income - bills - limits - extras }
    }

    public var limitsTotal: Money { Category.flexible.sum(data.limit) }

    /// Os limites ou, enquanto não há limite, a média do que se gasta.
    public var flexPlan: Money { limitsTotal.cents > 0 ? limitsTotal : flexAverage }

    public func forecast(_ c: Cycle) -> Forecast {
        Forecast(income: income(in: c), bills: data.bills.filter { $0.marks[c.key] != .skipped }.sum { amount(of: $0, in: c) },
                 limits: flexPlan, extras: data.plans[c.key]?.extrasTotal ?? .zero)
    }

    // MARK: Pode gastar hoje

    public struct Safe: Equatable, Sendable {
        public enum Reason: Equatable, Sendable { case balance, limit, over, empty }
        public var perDay: Money
        public var reason: Reason
        public var openBills: Money
    }

    public var limitsActive: Bool {
        limitsTotal.cents > 0 && (data.settings.limitsFrom.map { today >= $0 || current.start >= $0 } ?? true)
    }

    /// O menor entre o que a conta aguenta e o que os limites deixam.
    public var safe: Safe {
        let openBills = open(in: current).sum { amount(of: $0, in: current) }
        let coming = data.incomes.filter { i in
            i.enabled && received(i, in: current).cents == 0 && payday(of: i, in: current) > today
        }.sum { amount(of: $0, in: current) }
        let planned = data.plans[current.key]?.held ?? .zero
        let free = balance + coming - openBills - planned
        guard free.cents > 0 else { return Safe(perDay: .zero, reason: .empty, openBills: openBills) }
        let byBalance = free.divided(by: daysToNext)
        guard limitsActive else { return Safe(perDay: byBalance, reason: .balance, openBills: openBills) }
        let left = limitsTotal - flexSpent(in: current) + spentToday
        guard left.cents > 0 else { return Safe(perDay: .zero, reason: .over, openBills: openBills) }
        let byLimit = left.divided(by: daysToNext)
        return byLimit < byBalance ? Safe(perDay: byLimit, reason: .limit, openBills: openBills)
            : Safe(perDay: byBalance, reason: .balance, openBills: openBills)
    }

    /// Gasto do dia a dia de hoje.
    public var spentToday: Money {
        data.transactions.filter { $0.day == today && $0.counts && $0.category.isFlexible }.sum(\.spent)
    }

    // MARK: Categorias

    public struct CategoryLine: Identifiable, Equatable, Sendable {
        public var category: Category
        public var spent: Money
        /// O limite do mês, ou a média quando não há limite valendo.
        public var reference: Money
        public var isLimit: Bool
        public var id: String { category.rawValue }
        public var over: Money { spent - reference }
        public var progress: Double { reference.cents > 0 ? Double(max(spent.cents, 0)) / Double(reference.cents) : (spent.cents > 0 ? 1 : 0) }
    }

    public func lines(in c: Cycle) -> [CategoryLine] {
        let useLimits = limitsActive && c == current
        return Category.flexible.map { k in
            CategoryLine(category: k, spent: spent(k, in: c), reference: useLimits ? data.limit(k) : average(k), isLimit: useLimits)
        }
        .filter { $0.spent.cents > 0 || $0.reference.cents > 0 }
        .sorted { $0.spent > $1.spent }
    }

    // MARK: Casal

    public func partnerPix(in c: Cycle) -> [Transaction] {
        guard let p = data.partner else { return [] }
        return transactions(in: c).filter { !$0.ignored && Norm.matches($0.raw, p.matchers) }
    }

    public func partnerSent(_ label: PixLabel?, in c: Cycle) -> Money {
        partnerPix(in: c).filter { $0.isOut && $0.label == label }.sum(\.spent)
    }

    public func allowanceOverflow(in c: Cycle) -> Money {
        guard let b = data.bills.first(where: { $0.id == data.partner?.allowanceBillId }) else { return .zero }
        return max(.zero, partnerSent(.mesada, in: c) - b.amount)
    }

    // MARK: Cartões

    public struct Invoice: Equatable, Sendable {
        public var closes: Day
        public var due: Day
        public var purchases: [Transaction]
        public var total: Money { purchases.filter { $0.refundPairId == nil && !$0.ignored }.sum(\.spent) }
    }

    /// A fatura aberta: do dia seguinte ao último fechamento até o próximo.
    public func invoice(of card: Card) -> Invoice? {
        guard let closing = card.closingDay else { return nil }
        func close(_ y: Int, _ m: Int) -> Day { Day(y, m, min(closing, Day.lastDay(y, m))) }
        var end = close(today.year, today.month)
        if today > end { let n = Day(today.year, today.month, 1).adding(months: 1); end = close(n.year, n.month) }
        let p = Day(end.year, end.month, 1).adding(months: -1)
        let start = close(p.year, p.month).adding(days: 1)
        let dueDay = card.dueDay ?? closing
        var due = Day(end.year, end.month, min(dueDay, Day.lastDay(end.year, end.month)))
        if due <= end { let n = Day(end.year, end.month, 1).adding(months: 1); due = Day(n.year, n.month, min(dueDay, Day.lastDay(n.year, n.month))) }
        return Invoice(closes: end, due: due, purchases: data.transactions.filter {
            $0.cardId == card.id && $0.day >= start && $0.day <= end && $0.category != .fatura
        })
    }

    /// Parcelas já assumidas nos próximos meses. O primeiro valor é o da fatura aberta.
    public func committed(of card: Card, months: Int = 4) -> [Money] {
        guard let inv = invoice(of: card) else { return [] }
        var out = [inv.total] + Array(repeating: Money.zero, count: max(0, months - 1))
        for t in inv.purchases where t.refundPairId == nil && !t.ignored {
            guard let n = t.installment, let total = t.installments, total > n else { continue }
            for k in 1..<max(months, 1) where n + k <= total { out[k] += t.spent }
        }
        return out
    }

    // MARK: Posso comprar?

    public struct Purchase: Equatable, Sendable {
        public enum Verdict: Equatable, Sendable { case fits, tight, no }
        public struct Month: Identifiable, Equatable, Sendable {
            public var cycle: Cycle
            public var without: Money
            public var with: Money
            public var id: String { cycle.key }
        }
        public var verdict: Verdict
        public var months: [Month]
        public var installment: Money
    }

    public func canBuy(_ amount: Money, installments n: Int) -> Purchase {
        let times = max(n, 1), part = amount.divided(by: times)
        var months: [Purchase.Month] = [], sumWithout = Money.zero, sumWith = Money.zero
        var worst = Int.max, base = Int.max
        for k in 1...max(3, min(times, 12)) {
            let c = cycle(k), left = forecast(c).left
            let after = left - (k <= times ? part : .zero)
            months.append(.init(cycle: c, without: left, with: after))
            sumWithout += left
            sumWith += after
            worst = min(worst, sumWith.cents)
            base = min(base, sumWithout.cents)
        }
        // A sobra de um mês cobre o aperto do outro, então vale o acumulado.
        let cushion = max(forecast(next).income.cents / 20, 1)
        let verdict: Purchase.Verdict = worst < 0 ? .no : worst < cushion ? .tight : .fits
        return Purchase(verdict: verdict, months: months, installment: part)
    }

    // MARK: Perguntas

    public var questions: [Transaction] {
        data.transactions.filter { $0.question != nil && !$0.ignored }.sorted { $0.amount.magnitude > $1.amount.magnitude }
    }

    /// Lançamentos do mês atual que o app entendeu sozinho.
    public var understood: Int { transactions(in: current).filter { $0.question == nil }.count }
}
