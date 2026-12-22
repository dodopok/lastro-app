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
    /// Os dias do mês se o salário caísse na data prevista. É por eles que se sabe de que mês é cada vencimento.
    public let planned: ClosedRange<Day>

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
    let currentIndex: Int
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

    /// Cada mês leva o nome de quando cai a maior parte dos dias: salário do fim de dezembro abre janeiro.
    static func makeCycles(_ data: AppData, today: Day) -> [Cycle] {
        let main = data.incomes.first { $0.id == data.settings.anchorIncomeId } ?? data.incomes.first
        let received = Dictionary(grouping: data.transactions.filter { $0.incomeId != nil && !$0.ignored }, by: { $0.incomeId ?? "" })
            .mapValues { $0.map(\.day) }
        let now = MonthKey.index("\(today.year)-\(Day.pad(today.month))")
        var starts: [(day: Day, real: Bool, month: Int, planned: Day)] = []
        for month in (now - 14)...(now + 15) {
            let key = MonthKey.make(month)
            // Sem ninguém no lugar de quem saiu, a maior entrada daquele mês abre o mês.
            let anchor = main.flatMap { data.standIn(for: $0.id, in: key) ?? Engine.largest(data, in: key) ?? $0 }
            let rule = anchor?.rule ?? .day(1)
            let early = switch rule {
            case .businessDay: false
            case .businessDayFromEnd: true
            case .day(let n): n > 15
            }
            let base = month - (early ? 1 : 0)
            let predicted = rule.date(year: base / 12, month: base % 12 + 1)
            let days = anchor.flatMap { received[$0.id] } ?? []
            func far(_ d: Day) -> Int { abs(d.days(until: predicted)) }
            if let real = days.filter({ far($0) <= 9 }).min(by: { far($0) < far($1) }) {
                starts.append((real, true, month, predicted))
            } else if predicted <= today, today.days(until: predicted) > -4, !days.isEmpty {
                // Atrasou: o mês só vira quando o dinheiro cai, com até 3 dias de tolerância.
                starts.append((today.adding(days: 1), false, month, predicted))
            } else {
                starts.append((predicted, false, month, predicted))
            }
        }
        return zip(starts, starts.dropFirst()).compactMap { a, b in
            guard a.day < b.day else { return nil }
            return Cycle(start: a.day, end: b.day.adding(days: -1), key: MonthKey.make(a.month), year: a.month / 12, month: a.month % 12 + 1, received: a.real,
                         planned: a.planned...max(a.planned, b.planned.adding(days: -1)))
        }
    }

    private static func largest(_ data: AppData, in month: String) -> Income? {
        data.incomes.filter { $0.enabled && !$0.varies && $0.isActive(month) }
            .reduce(nil) { best, i in best.map { i.amount(at: month) > $0.amount(at: month) ? i : $0 } ?? i }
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
        let paid = payments(of: b, in: c)
        if !paid.isEmpty { return .paid(paid.sum(\.spent), paid.map(\.day).max()) }
        switch b.marks[c.key] {
        case .paid: return .paid(amount(of: b, in: c), nil)
        case .skipped: return .skipped
        case nil: return .open
        }
    }

    private func before(_ c: Cycle) -> Cycle? { cycles.firstIndex(of: c).flatMap { $0 > 0 ? cycles[$0 - 1] : nil } }

    /// A conta do mês passado ainda vale neste: a parcela já estava anotada, ou o vencimento cai depois que o salário chegou.
    /// Fora disso não cobra, para não inventar atraso.
    private func lasts(_ b: Bill, _ old: Cycle, into c: Cycle) -> Bool {
        guard let day = dueDate(of: b, in: old), amount(of: b, in: old).cents > 0 else { return false }
        return b.itemsFrom.map { $0 <= old.key } == true || day >= c.start
    }

    /// O pagamento feito neste mês que quita o mês passado: bem antes do vencimento daqui, com a de lá sem pagamento no banco.
    private func settlesPrevious(_ b: Bill, in c: Cycle) -> Transaction? {
        guard let day = dueDate(of: b, in: c), let old = before(c), b.marks[old.key] != .skipped,
              let t = own(b, in: c).min(by: { $0.day < $1.day }), t.day < day.adding(days: -5), lasts(b, old, into: c) else { return nil }
        let moved = settlesPrevious(b, in: old)
        return own(b, in: old).contains { $0.id != moved?.id } ? nil : t
    }

    private func own(_ b: Bill, in c: Cycle) -> [Transaction] { transactions(in: c).filter { $0.billId == b.id && !$0.ignored && $0.isOut } }

    /// O que o banco mostra que pagou a conta deste mês, mesmo que tenha saído depois que o salário virou o mês.
    private func payments(of b: Bill, in c: Cycle) -> [Transaction] {
        let moved = settlesPrevious(b, in: c)
        let mine = own(b, in: c).filter { $0.id != moved?.id }
        guard mine.isEmpty, let i = cycles.firstIndex(of: c), i + 1 < cycles.count, let late = settlesPrevious(b, in: cycles[i + 1]) else { return mine }
        return [late]
    }

    /// Contas do mês passado que ainda estão em aberto.
    public var carried: (cycle: Cycle, bills: [Bill])? {
        guard let old = before(current) else { return nil }
        let list = data.bills.filter { lasts($0, old, into: current) && state(of: $0, in: old) == .open }
        return list.isEmpty ? nil : (old, list)
    }

    /// O mês em que a conta precisa de atenção: o passado, se ela ficou em aberto, ou o atual.
    public func pending(_ b: Bill) -> Cycle {
        carried.flatMap { old in old.bills.contains { $0.id == b.id } ? old.cycle : nil } ?? current
    }

    /// As contas do mês. Uma dívida em parcelas some no mês em que não vence nada.
    public func bills(in c: Cycle) -> [Bill] {
        data.bills.filter { b in
            guard b.hasItems, b.itemsDue(in: c.key).cents == 0 else { return true }
            if case .paid = state(of: b, in: c) { return true }
            return false
        }
    }

    public func open(in c: Cycle) -> [Bill] { bills(in: c).filter { state(of: $0, in: c) == .open } }

    /// Quem paga a conta naquele mês, já contando troca de emprego.
    public func payer(of b: Bill, in c: Cycle) -> Income? { b.incomeId.flatMap { data.standIn(for: $0, in: c.key) } }

    /// O valor da conta no mês, já com o desconto da mesada.
    public func amount(of b: Bill, in c: Cycle) -> Money {
        if b.hasItems { return b.itemsDue(in: c.key) }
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

    /// Entrada que varia só conta depois que cai.
    public func amount(of i: Income, in c: Cycle) -> Money {
        if i.varies { return received(i, in: c) }
        return i.isActive(c.key) ? i.amount(at: c.key) + (i.extras[c.key]?.amount ?? .zero) : .zero
    }

    /// O valor mais recente, quando os dois últimos recebimentos vieram diferentes do plano, para o mesmo lado.
    public func drift(of i: Income) -> Money? {
        // Um aumento já marcado para o mês que vem não é engano.
        guard i.enabled, !i.varies, i.isActive(next.key), i.amount(at: next.key) == i.amount(at: current.key) else { return nil }
        let seen = withData.suffix(3).filter { received(i, in: $0).cents > 0 && i.isActive($0.key) }.suffix(2)
        guard seen.count == 2 else { return nil }
        let got = seen.map { received(i, in: $0) - (i.extras[$0.key]?.amount ?? .zero) }, plan = i.amount(at: next.key).cents
        let off = got.map { ($0.cents - plan) * 100 }
        return off.allSatisfy { $0 > plan * 3 } || off.allSatisfy { $0 < -plan * 3 } ? got.last : nil
    }

    public struct Sender: Identifiable, Equatable, Sendable {
        public var pattern: String
        public var list: [Transaction]
        public var total: Money { list.sum(\.amount) }
        public var id: String { pattern }
    }

    /// Quem já mandou dinheiro mais de uma vez e ainda não é uma entrada.
    public var unclaimed: [Sender] {
        let known = data.settings.ownMatchers + (data.partner?.matchers ?? []) + ["REND PAGO APLIC", "RENDIMENTOS", "COFRINHO"]
        var by: [String: [Transaction]] = [:]
        for t in data.transactions where !t.isOut && t.cardId == nil && t.incomeId == nil && t.refundPairId == nil && !t.ignored && !t.isByHand {
            guard t.category == .renda || t.category == .proprias, !Norm.matches(t.raw, known) else { continue }
            let k = Norm.key(Merchants.clean(t.raw))
            if k.count >= 3, !known.contains(where: { Norm.key($0).contains(k) }) { by[k, default: []].append(t) }
        }
        return by.map { Sender(pattern: $0.key, list: $0.value) }.filter { $0.list.count > 1 && $0.total.cents >= 50_000 }
            .sorted { ($1.total, $0.pattern) < ($0.total, $1.pattern) }
    }

    public func income(in c: Cycle) -> Money { data.incomes.filter(\.enabled).sum { amount(of: $0, in: c) } }

    /// Quando a entrada cai dentro do mês. A do salário principal é o próprio começo.
    public func payday(of i: Income, in c: Cycle) -> Day {
        for m in [Day(c.start.year, c.start.month, 1), Day(c.start.year, c.start.month, 1).adding(months: 1)] {
            let d = i.rule.date(year: m.year, month: m.month)
            if c.contains(d) { return d }
        }
        return c.start
    }

    /// O próximo recebimento desta entrada, ou o que acabou de vencer e ainda não caiu.
    public func due(_ i: Income) -> (cycle: Cycle, amount: Money, gap: Int) {
        func gap(_ c: Cycle) -> Int { abs(payday(of: i, in: c).days(until: today)) }
        let open = [current, next].filter { i.isActive($0.key) && received(i, in: $0).cents == 0 }
        let c = open.reduce(nil) { best, c in best.map { gap(c) < gap($0) ? c : $0 } ?? c } ?? next
        return (c, amount(of: i, in: c), gap(c))
    }

    public func received(_ i: Income, in c: Cycle) -> Money {
        transactions(in: c).filter { $0.incomeId == i.id && !$0.ignored }.sum(\.amount)
    }

    public func received(in c: Cycle) -> Money {
        transactions(in: c).filter { $0.counts && $0.category == .renda && $0.incomeId != nil }.sum(\.amount)
    }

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
        public struct Month: Identifiable, Equatable, Sendable {
            public var key: String
            public var amount: Money
            public var id: String { key }
        }
        public var items: [Line]
        /// O que o banco mostrou que já foi mandado.
        public var sent: [Transaction]
        /// O próximo mês a pagar.
        public var from: String
        public var months: [Month]
        /// O que foi mandado a mais (ou a menos) do que as parcelas pediam.
        public var difference: Money
        public var total: Money { sent.sum(\.spent) }
        public var left: Money { items.sum(\.left) }
        public var end: String? { items.filter { $0.left.cents > 0 }.compactMap(\.end).max() }
    }

    /// O que já foi mandado e o que falta de uma dívida em parcelas.
    public func tab(of b: Bill) -> Tab {
        let now = pending(b), settled = state(of: b, in: now) != .open || b.itemsDue(in: now.key).cents == 0
        let from = settled ? next.key : now.key, start = b.itemsFrom ?? from
        let lines = (b.items ?? []).map { x in
            let before = max(0, MonthKey.index(from) - MonthKey.index(x.first)), done = min(before, x.count ?? before)
            return Tab.Line(item: x, done: done, left: x.count.map { x.amount * ($0 - done) } ?? .zero, end: x.count.map { MonthKey.shift(x.first, $0 - 1) })
        }
        var difference = Money.zero
        for c in cycles where c.key >= start && c.key < from {
            difference -= b.itemsDue(in: c.key)
            if case .paid(let m, _) = state(of: b, in: c) { difference += m }
        }
        return Tab(items: lines, sent: data.transactions.filter { $0.billId == b.id && !$0.ignored && $0.isOut }, from: from,
                   months: (0..<6).map { MonthKey.shift(from, $0) }.map { .init(key: $0, amount: b.itemsDue(in: $0)) }, difference: difference)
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

    /// O que ainda cai neste mês.
    public func coming(in c: Cycle) -> Money {
        data.incomes.filter { $0.enabled && $0.isActive(c.key) && received($0, in: c).cents == 0 && payday(of: $0, in: c) > today }.sum { amount(of: $0, in: c) }
    }

    /// O dia em que a conta do mês vence, uma vez por mês mesmo que o salário caia antes ou depois. Fim de semana e feriado passam pro próximo dia útil.
    public func dueDate(of b: Bill, in c: Cycle) -> Day? {
        guard let n = b.dueDay else { return nil }
        let first = Day(c.planned.lowerBound.year, c.planned.lowerBound.month, 1)
        for m in [first, first.adding(months: 1)] {
            var d = Day(m.year, m.month, min(max(n, 1), Day.lastDay(m.year, m.month)))
            guard c.planned.contains(d) else { continue }
            while !BankCalendar.isBusinessDay(d) { d = d.adding(days: 1) }
            return d
        }
        return nil
    }

    /// O que sai por mês e nenhuma conta, entrada ou limite cobre. Pix que volta do par abate.
    public var outside: (partner: Money, others: Money, total: Money) {
        let base = averageBase
        func mean(_ f: (Transaction) -> Bool) -> Money {
            let all = base.reduce(0) { a, c in
                a - transactions(in: c).filter { $0.counts && $0.billId == nil && $0.incomeId == nil && !$0.category.isFlexible && $0.category != .renda && f($0) }.sum(\.amount).cents
            }
            return max(.zero, Money(cents: all).divided(by: base.count))
        }
        let partner = mean { $0.category == .parceiro }, others = mean { $0.category != .parceiro }
        return (partner, others, partner + others)
    }

    /// Limites que cabem no que sobra do mês, tirando do que não é necessidade. Vazio se nem assim cabe.
    public func fitLimits(_ c: Cycle) -> [Category: Money]? {
        let f = forecast(c), room = (f.income - f.bills - f.extras).cents
        func now(_ k: Category) -> Int { (limitsTotal.cents > 0 ? data.limit(k) : average(k)).cents }
        let keep = Category.needed.map(now).reduce(0, +), rest = f.limits.cents - keep
        guard room > keep, rest > 0 else { return nil }
        return Dictionary(uniqueKeysWithValues: Category.flexible.map { k in
            (k, Money(cents: room >= f.limits.cents || Category.needed.contains(k) ? now(k) : now(k) * (room - keep) / rest / 5000 * 5000))
        })
    }

    /// O menor entre o que a conta aguenta e o que os limites deixam.
    public var safe: Safe {
        let old = carried
        let openBills = open(in: current).sum { amount(of: $0, in: current) } + (old?.bills.sum { amount(of: $0, in: old!.cycle) } ?? .zero)
        let planned = data.plans[current.key]?.held ?? .zero
        let free = balance + coming(in: current) - openBills - planned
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
