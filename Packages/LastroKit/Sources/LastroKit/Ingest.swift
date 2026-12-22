import Foundation

/// Coloca lançamentos do banco dentro dos dados, sem repetir e já entendidos.
public struct IngestResult: Equatable, Sendable {
    public var added = 0
    /// Já existiam por aviso ou à mão e o banco confirmou.
    public var confirmed = 0
    public var questions = 0
    public init() {}
}

extension AppData {
    /// Pix menor que isto não vira pergunta.
    static let askAbove = Money(cents: 10_000)

    @discardableResult
    public mutating func ingest(_ entries: [BankEntry]) -> IngestResult {
        repair()
        var result = IngestResult()
        var known = Set(transactions.compactMap(\.providerId))
        // Cada lançamento antigo só pode confirmar um novo.
        var taken = Set<String>()
        var fresh = Set<String>()

        for e in entries.sorted(by: { ($0.day, $0.raw) < ($1.day, $1.raw) }) {
            if let p = e.providerId {
                if known.contains(p) { continue }
                known.insert(p)
            }
            if let i = handTwin(of: e, excluding: taken) ?? twin(of: e, excluding: taken) {
                taken.insert(transactions[i].id)
                if transactions[i].isByHand {
                    transactions[i].amount = e.amount
                    transactions[i].raw = e.raw
                }
                if e.source == .banco || transactions[i].source == .aviso || transactions[i].source == .manual {
                    // O banco manda no valor, no dia e no texto. A pessoa manda no resto.
                    transactions[i].providerId = e.providerId ?? transactions[i].providerId
                    transactions[i].accountId = e.accountId ?? transactions[i].accountId
                    transactions[i].cardId = e.cardId ?? transactions[i].cardId
                    transactions[i].day = e.day
                    transactions[i].source = e.source
                    transactions[i].installment = e.installment ?? transactions[i].installment
                    transactions[i].installments = e.installments ?? transactions[i].installments
                }
                result.confirmed += 1
                continue
            }
            let tx = understand(e)
            taken.insert(tx.id)
            fresh.insert(tx.id)
            transactions.append(tx)
            result.added += 1
        }
        if !fresh.isEmpty {
            pairRefunds()
            groupSplits(among: fresh)
        }
        transactions.sort { ($0.day, $0.createdAt, $0.id) > ($1.day, $1.createdAt, $1.id) }
        result.questions = transactions.filter { fresh.contains($0.id) && $0.question != nil }.count
        return result
    }

    /// O que a pessoa anotou em "Recebi" e agora chegou pelo banco. O valor digitado pode ser aproximado, então vale a entrada.
    private func handTwin(of e: BankEntry, excluding taken: Set<String>) -> Int? {
        guard e.amount.cents > 0, e.cardId == nil else { return nil }
        return transactions.indices.filter { j in
            let t = transactions[j]
            // Fim de semana com feriado empurra a data do banco em até 4 dias.
            return t.isByHand && !taken.contains(t.id) && abs(t.day.days(until: e.day)) <= 4 && (t.amount == e.amount || sameIncome(t, e))
        }.min { a, b in
            func rank(_ j: Int) -> Int { (transactions[j].amount == e.amount ? 0 : 100) + abs(transactions[j].day.days(until: e.day)) }
            return rank(a) < rank(b)
        }
    }

    private func sameIncome(_ t: Transaction, _ e: BankEntry) -> Bool {
        guard let i = incomes.first(where: { $0.id == t.incomeId }), Norm.matches(e.raw, i.matchers) else { return false }
        // Quem paga pode ser o mesmo em duas entradas.
        if let known = expectedIncome(in: incomes, raw: e.raw, day: e.day, value: e.amount) {
            return known.id == i.id && (!i.varies || near(e.amount, t.amount, 15))
        }
        return e.amount.cents * 100 >= t.amount.cents * 40 && e.amount.cents * 100 <= t.amount.cents * 160
    }

    /// O mesmo gasto que já está aqui por outro caminho.
    private func twin(of e: BankEntry, excluding taken: Set<String>) -> Int? {
        var best: (index: Int, distance: Int)?
        for (i, t) in transactions.enumerated() {
            guard t.amount == e.amount, !taken.contains(t.id) else { continue }
            // Dois lançamentos do mesmo banco são dois gastos, mesmo com valor igual.
            if e.providerId != nil, t.providerId != nil, t.source == e.source { continue }
            if let a = e.cardId, let b = t.cardId, a != b { continue }
            // Compra no cartão e débito na conta só se confundem quando um deles é aviso, que nem sempre diz de onde saiu.
            if (e.cardId == nil) != (t.cardId == nil), e.source != .aviso, t.source != .aviso { continue }
            let distance = abs(t.day.days(until: e.day))
            let window: Int
            switch (t.source, e.source) {
            case (.aviso, .aviso):
                // Apple Pay e aviso do banco falam da mesma compra com minutos de diferença.
                guard abs(t.createdAt.timeIntervalSince(e.createdAt)) < 600 else { continue }
                window = 1
            // Aviso novo de valor igual ao de ontem é gasto novo. Só repete se for do mesmo dia.
            case (_, .aviso): window = 0
            case (.manual, _), (.aviso, _): window = 3
            case (_, .manual): continue
            default: window = 1
            }
            guard distance <= window else { continue }
            if best == nil || distance < best!.distance { best = (i, distance) }
        }
        return best?.index
    }

    /// Descobre o que é o lançamento. Quando não dá para saber, deixa uma pergunta.
    public func understand(_ e: BankEntry) -> Transaction {
        let hit = Merchants.identify(e.raw)
        let key = Norm.key(e.raw)
        let out = e.amount.cents < 0
        let value = e.amount.magnitude
        var t = Transaction(day: e.day, amount: e.amount, title: hit.title, raw: e.raw, category: hit.category ?? .compras,
                            source: e.source, accountId: e.accountId, cardId: e.cardId, providerId: e.providerId,
                            installment: e.installment, installments: e.installments, createdAt: e.createdAt)
        if e.cardId != nil {
            t.spender = .casa
            // No cartão, crédito sem ser estorno é a fatura sendo paga.
            if !out, Norm.matches(e.raw, ["PAGAMENTO", "PAGTO", "PGTO"]) { t.category = .fatura }
        }

        // 1. Salários e outras entradas esperadas. Vêm antes do que foi ensinado: uma regra pelo nome não pode esconder o salário.
        if !out, let i = expectedIncome(in: incomes, raw: e.raw, day: e.day, value: value) {
            t.title = i.name
            t.category = .renda
            t.incomeId = i.id
            return t
        }

        // 2. O que a pessoa já ensinou.
        if let r = rules.first(where: { r in
            r.incoming == !out && Norm.matches(e.raw, [r.pattern]) && (r.near.map { near(value, $0, 15) } ?? true)
        }) {
            t.category = r.category
            t.billId = r.billId
            t.label = r.label
            if let b = bills.first(where: { $0.id == r.billId }) { t.title = b.name }
            return t
        }

        if !out, let i = changedIncome(raw: e.raw, day: e.day, value: value) {
            t.title = i.name
            t.category = .renda
            t.incomeId = i.id
            t.question = .incomeChange(incomeId: i.id)
            return t
        }

        // 3. Contas fixas.
        if out, e.cardId == nil {
            let candidates = bills.filter { Norm.matches(e.raw, $0.matchers) }
            if let b = candidates.min(by: { distance(value, $0.amount) < distance(value, $1.amount) }) {
                // O que se paga em parcelas a uma pessoa muda de mês para mês.
                if near(value, b.amount, 35) || (b.hasItems && value.cents * 5 >= b.amount.cents) {
                    t.title = b.name
                    t.category = b.cardId == nil ? b.category : .fatura
                    t.billId = b.id
                    if let c = b.cardId { t.label = .fatura(cardId: c) }
                    if b.id == partner?.allowanceBillId { t.label = .mesada }
                    return t
                }
                // Mesmo destino, valor estranho: confirma antes de dar baixa.
                if partner.map({ Norm.matches(e.raw, $0.matchers) }) != true, value >= Self.askAbove {
                    t.category = b.category
                    t.question = .bill(billId: b.id)
                    return t
                }
            }
            if let c = cards.first(where: { Norm.matches(e.raw, $0.matchers) }) {
                t.title = "Fatura \(c.name)"
                t.category = .fatura
                t.label = .fatura(cardId: c.id)
                t.billId = bills.first { $0.cardId == c.id }?.id
                return t
            }
        }

        // 4. Pix entre o casal.
        if let p = partner, Norm.matches(e.raw, p.matchers) {
            t.title = p.name
            t.category = .parceiro
            if out, value >= Self.askAbove { t.question = .partnerPix }
            return t
        }

        // 5. Dinheiro indo de uma conta sua para outra, e rendimento automático.
        if Norm.matches(e.raw, settings.ownMatchers) || Norm.matches(e.raw, ["REND PAGO APLIC", "RENDIMENTOS", "COFRINHO", "APLICACAO AUT"]) {
            t.title = Norm.matches(e.raw, settings.ownMatchers) ? "Entre suas contas" : "Rendimento da conta"
            t.category = .proprias
            return t
        }

        // Saque muda de lugar. O gasto é o que a pessoa anotar em dinheiro.
        if out, key.contains("SAQUE") {
            t.title = "Saque em dinheiro"
            t.category = .proprias
            return t
        }

        // 6. O resto.
        if !out {
            if key.contains("ESTORNO") || key.contains("DEVOLV") || key.contains("AJUSTE") || e.cardId != nil {
                return t
            }
            t.category = .renda
            if value >= Self.askAbove { t.question = .incoming }
        } else if hit.category == nil {
            let isPix = key.contains("PIX") || key.contains("TRANSF") || key.contains("TED")
            if isPix {
                t.category = .pessoas
                if value >= Self.askAbove { t.question = .outgoing }
            } else if key.contains("COMPRA") || e.cardId != nil {
                t.category = .restaurantes
                t.question = value >= Self.askAbove ? .outgoing : nil
            } else {
                t.question = value >= Self.askAbove ? .outgoing : nil
            }
        }
        return t
    }

    private func near(_ a: Money, _ b: Money, _ percent: Int) -> Bool {
        abs(a.cents - b.cents) * 100 <= b.cents * percent
    }

    private func distance(_ a: Money, _ b: Money) -> Int { abs(a.cents - b.cents) }

    /// Entre as entradas com esse nome, a que costuma cair mais perto deste dia. Quem paga pode ser o mesmo em duas delas.
    private func expectedIncome(in list: [Income], raw: String, day: Day, value: Money) -> Income? {
        list.filter { i in
            guard Norm.matches(raw, i.matchers) else { return false }
            return i.tolerance == 0 || i.varies || ([i.amount] + (i.changes ?? [:]).values).contains { a in
                near(value, a, i.tolerance) || i.extras.values.contains { near(value, a + $0.amount, 15) }
            }
        }.reduce(nil) { best, i in best.map { payGap(i, day) < payGap($0, day) ? i : $0 } ?? i }
    }

    /// Caiu no dia do salário, de quem paga o salário, mas com outro valor.
    private func changedIncome(raw: String, day: Day, value: Money) -> Income? {
        guard value >= Self.askAbove else { return nil }
        let month = "\(day.year)-\(Day.pad(day.month))"
        return incomes.first { i in
            let usual = i.amount(at: month).cents
            return i.enabled && !i.varies && i.isActive(month) && Norm.matches(raw, i.matchers) && payGap(i, day) <= 3
                && value.cents * 100 >= usual * 40 && value.cents * 100 <= usual * 160
                && !transactions.contains { $0.incomeId == i.id && abs($0.day.days(until: day)) <= 12 }
        }
    }

    private func payGap(_ i: Income, _ day: Day) -> Int {
        (-1...1).map { k in
            let m = Day(day.year, day.month, 1).adding(months: k)
            return abs(i.rule.date(year: m.year, month: m.month).days(until: day))
        }.min() ?? 0
    }

    // MARK: Limpeza

    /// Uma regra com o nome da própria pessoa pegaria todo Pix entre as contas dela como se fosse renda.
    private func tooBroad(_ pattern: String, incoming: Bool) -> Bool {
        incoming && (settings.ownMatchers + incomes.flatMap(\.matchers)).contains { Norm.key($0).contains(pattern) }
    }

    /// Só letras e números, para comparar "-IFD E" com "Ifd*e".
    private func letters(_ s: String) -> String { Norm.key(s).filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }

    /// Tira o que atrapalha as contas: regra larga demais e o que veio do arquivo e o banco repetiu com outra data.
    public mutating func repair() {
        rules = rules.filter { !tooBroad($0.pattern, incoming: $0.incoming) }
        var taken = Set<Int>(), gone: [String: String] = [:]
        for t in transactions where t.source == .arquivo && t.cardId == nil && t.amount.magnitude.cents >= 100 {
            let same = transactions.indices.filter { j in
                let x = transactions[j]
                return x.source == .banco && x.cardId == nil && x.amount == t.amount && !taken.contains(j)
                    && abs(x.day.days(until: t.day)) <= 4 && letters(x.raw) == letters(t.raw)
            }.min { abs(transactions[$0].day.days(until: t.day)) < abs(transactions[$1].day.days(until: t.day)) }
            guard let j = same else { continue }
            taken.insert(j)
            gone[t.id] = transactions[j].id
            transactions[j].billId = transactions[j].billId ?? t.billId
            transactions[j].incomeId = transactions[j].incomeId ?? t.incomeId
            transactions[j].label = transactions[j].label ?? t.label
            transactions[j].refundPairId = transactions[j].refundPairId ?? t.refundPairId
            if t.edited, !transactions[j].edited {
                transactions[j].category = t.category
                transactions[j].title = t.title
                transactions[j].ignored = t.ignored
                transactions[j].edited = true
            }
        }
        guard !gone.isEmpty else { return }
        transactions.removeAll { gone[$0.id] != nil }
        for j in transactions.indices {
            if let id = transactions[j].refundPairId.flatMap({ gone[$0] }) { transactions[j].refundPairId = id }
        }
    }

    /// Liga a uma entrada o que já tinha chegado dela.
    public mutating func claim(_ i: Income) {
        for j in transactions.indices {
            let t = transactions[j]
            guard !t.isOut, t.incomeId == nil, t.refundPairId == nil, t.cardId == nil,
                  expectedIncome(in: [i], raw: t.raw, day: t.day, value: t.amount) != nil else { continue }
            transactions[j].incomeId = i.id
            transactions[j].title = i.name
            transactions[j].category = .renda
            transactions[j].question = nil
        }
    }

    /// Troca as compras de uma dívida e guarda na conta o valor do próximo mês a pagar.
    public mutating func setItems(_ items: [Bill.Item], of billId: String, from month: String) {
        guard let i = bills.firstIndex(where: { $0.id == billId }) else { return }
        guard !items.isEmpty else {
            bills[i].items = nil
            bills[i].itemsFrom = nil
            return
        }
        bills[i].items = items
        bills[i].itemsFrom = bills[i].itemsFrom ?? month
        bills[i].debtLeft = nil
        let due = bills[i].itemsDue(in: month)
        if due.cents > 0 { bills[i].amount = due }
    }

    /// Junta cada estorno com a compra dele. As duas somem das contas.
    mutating func pairRefunds() {
        for r in transactions.indices {
            let t = transactions[r]
            let k = Norm.key(t.raw)
            guard !t.isOut, t.refundPairId == nil, !t.edited, t.incomeId == nil,
                  k.contains("ESTORNO") || k.contains("DEVOLV") || t.cardId != nil && t.category != .fatura else { continue }
            let match = transactions.indices.filter { i in
                let c = transactions[i]
                return c.isOut && c.refundPairId == nil && c.amount == -t.amount && c.billId == nil && c.cardId == t.cardId
                    && (0...60).contains(c.day.days(until: t.day))
            }.min { transactions[$0].day.days(until: t.day) < transactions[$1].day.days(until: t.day) }
            guard let m = match else { continue }
            transactions[r].refundPairId = transactions[m].id
            transactions[m].refundPairId = t.id
            transactions[r].question = nil
            transactions[m].question = nil
        }
    }

    /// Vários Pix iguais no mesmo dia costumam ser uma vaquinha. Vira uma pergunta só.
    mutating func groupSplits(among fresh: Set<String>) {
        let candidates = transactions.filter {
            fresh.contains($0.id) && !$0.isOut && $0.category == .renda && $0.incomeId == nil && $0.refundPairId == nil
        }
        for (_, group) in Dictionary(grouping: candidates, by: { "\($0.day.iso)|\($0.amount.cents)" }) where group.count >= 3 {
            let first = group.map(\.id).min()
            for i in transactions.indices where group.contains(where: { $0.id == transactions[i].id }) {
                transactions[i].question = transactions[i].id == first ? .split(count: group.count) : nil
            }
        }
    }

    // MARK: Recebi

    public struct Noted: Equatable, Sendable {
        public var transaction: Transaction
        /// Mesmo valor: anotar de novo seria em dobro.
        public var same: Bool
    }

    /// O que já está anotado e pode ser este mesmo recebimento.
    public func noted(incomeId: String?, amount: Money, day: Day) -> Noted? {
        let near = transactions.filter { !$0.isOut && $0.cardId == nil && $0.refundPairId == nil && !$0.ignored && abs($0.day.days(until: day)) <= 4 }
        if let t = near.first(where: { $0.amount == amount && ($0.incomeId == incomeId || $0.incomeId == nil || incomeId == nil) }) { return Noted(transaction: t, same: true) }
        return near.first { incomeId != nil && $0.incomeId == incomeId }.map { Noted(transaction: $0, same: false) }
    }

    /// Anota um dinheiro que caiu na conta antes de o banco mostrar. Conta no saldo e espera o banco confirmar.
    @discardableResult
    public mutating func receive(_ amount: Money, incomeId: String?, name: String = "", day: Day, at date: Date) -> Transaction? {
        guard amount.cents > 0, noted(incomeId: incomeId, amount: amount, day: day)?.same != true else { return nil }
        let i = incomes.first { $0.id == incomeId }, title = i?.name ?? (name.isEmpty ? "Recebimento" : name)
        var t = Transaction(day: day, amount: amount, title: title, raw: Transaction.byHand, category: .renda, source: .aviso, edited: true, createdAt: date)
        t.incomeId = i?.id
        transactions.append(t)
        transactions.sort { ($0.day, $0.createdAt, $0.id) > ($1.day, $1.createdAt, $1.id) }
        return t
    }

    // MARK: Avisos do iPhone

    /// Anota um aviso do banco. Devolve o lançamento quando criou um.
    @discardableResult
    public mutating func register(notice text: String, at date: Date) -> Transaction? {
        guard let n = NoticeParser.parse(text) else {
            log(text, .ignorado, at: date)
            return nil
        }
        return register(amount: n.signed, party: n.party, prefix: Self.prefix(n.kind), cardHint: n.cardHint, text: text, at: date)
    }

    /// Anota uma compra por aproximação, vinda da Carteira do iPhone.
    @discardableResult
    public mutating func register(applePay amount: Money, merchant: String, card: String?, at date: Date) -> Transaction? {
        guard amount.cents > 0 else { return nil }
        return register(amount: -amount, party: merchant, prefix: "COMPRA", cardHint: card,
                        text: "Apple Pay: \(BRL.format(amount)) em \(merchant)", at: date)
    }

    private mutating func register(amount: Money, party: String, prefix: String, cardHint: String?, text: String, at date: Date) -> Transaction? {
        let card = cardHint.flatMap(card(matching:))
        let entry = BankEntry(cardId: card?.id, day: Day(date: date), amount: amount,
                              raw: "\(prefix) \(party)".trimmingCharacters(in: .whitespaces), source: .aviso, createdAt: date)
        let before = Set(transactions.map(\.id))
        ingest([entry])
        guard let t = transactions.first(where: { !before.contains($0.id) }) else {
            log(text, .repetido, at: date)
            return nil
        }
        log(text, .anotado, at: date, id: t.id)
        return t
    }

    static func prefix(_ k: Notice.Kind) -> String {
        switch k {
        case .compra: "COMPRA"
        case .pixEnviado: "PIX ENVIADO"
        case .pixRecebido: "PIX RECEBIDO"
        case .estorno: "ESTORNO"
        case .pagamento: "PAGAMENTO"
        }
    }

    /// Acha o cartão pelo final ou pelo nome que a Carteira mostra.
    func card(matching hint: String) -> Card? {
        let h = Norm.key(hint)
        return cards.first { c in
            if let a = accounts.first(where: { $0.id == c.accountId }), h.count == 4, Norm.key(a.name).hasSuffix(h) { return true }
            let n = Norm.key(c.name)
            return h.count > 4 && (h.contains(n) || n.contains(h))
        }
    }

    private mutating func log(_ text: String, _ o: NoticeLog.Outcome, at: Date, id: String? = nil) {
        notices.insert(NoticeLog(at: at, text: text, outcome: o, transactionId: id), at: 0)
        if notices.count > 40 { notices.removeLast(notices.count - 40) }
    }

    // MARK: Respostas

    /// Responde uma pergunta. Com `remember`, a próxima parecida já vem resolvida.
    public mutating func answer(_ id: String, category: Category? = nil, billId: String? = nil, label: PixLabel? = nil,
                                incomeId: String? = nil, change: IncomeChange? = nil, remember: Bool = false) {
        guard let i = transactions.firstIndex(where: { $0.id == id }) else { return }
        let question = transactions[i].question
        var targets = [i]
        if case .split = question {
            let t = transactions[i]
            targets = transactions.indices.filter {
                transactions[$0].day == t.day && transactions[$0].amount == t.amount && transactions[$0].category == t.category
            }
        }
        let income = incomes.firstIndex { $0.id == incomeId }
        if let income, let change { apply(change, of: transactions[i], to: income) }
        for j in targets {
            if let category { transactions[j].category = category }
            if let income {
                transactions[j].incomeId = incomes[income].id
                transactions[j].title = incomes[income].name
                transactions[j].category = .renda
            } else if case .incomeChange = transactions[j].question {
                transactions[j].incomeId = nil
            }
            if let billId, let b = bills.first(where: { $0.id == billId }) {
                transactions[j].billId = billId
                transactions[j].title = b.name
                transactions[j].category = b.cardId == nil ? b.category : .fatura
            }
            if let label {
                transactions[j].label = label
                if case .fatura(let card) = label {
                    transactions[j].category = .fatura
                    transactions[j].billId = bills.first { $0.cardId == card }?.id
                } else {
                    transactions[j].category = .parceiro
                    transactions[j].billId = nil
                }
                if label == .mesada, let b = partner?.allowanceBillId { transactions[j].billId = b }
            }
            transactions[j].question = nil
            transactions[j].edited = true
        }
        if let income {
            let raw = transactions[i].raw, pattern = Norm.key(Merchants.clean(raw))
            if remember, pattern.count >= 3, !Norm.matches(raw, incomes[income].matchers) { incomes[income].matchers.append(pattern) }
        } else if remember {
            learn(from: transactions[i])
        }
    }

    public enum IncomeChange: Sendable { case always, once }

    /// O valor que caiu vira o novo normal, ou fica só neste mês.
    private mutating func apply(_ how: IncomeChange, of t: Transaction, to i: Int) {
        let month = Engine(self, today: t.day).current.key, usual = incomes[i].amount(at: month)
        switch how {
        case .always: incomes[i].changes = (incomes[i].changes ?? [:]).merging([month: t.amount - (incomes[i].extras[month]?.amount ?? .zero)]) { $1 }
        case .once: incomes[i].extras[month] = .init(amount: t.amount - usual, reason: "valor diferente")
        }
    }

    /// Guarda a escolha como regra. Uma regra nova sobre o mesmo nome troca a antiga.
    public mutating func learn(from t: Transaction) {
        let isPartner = partner.map { Norm.matches(t.raw, $0.matchers) } ?? false
        let pattern = Norm.key(Merchants.clean(t.raw))
        guard pattern.count >= 3, !tooBroad(pattern, incoming: !t.isOut) else { return }
        // Com a mesma pessoa, o valor é o que separa um motivo do outro.
        let near = isPartner || t.billId != nil ? t.amount.magnitude : nil
        let who = Norm.title(Merchants.clean(t.raw))
        let what: String
        if let b = bills.first(where: { $0.id == t.billId }) { what = b.name }
        else if case .casa = t.label { what = "gasto da casa" }
        else if case .fatura(let c) = t.label { what = "fatura \(cards.first { $0.id == c }?.name ?? "do cartão")" }
        else { what = t.category.name }
        let text = near.map { "\(who), perto de \(BRL.rounded($0)): \(what)" } ?? "\(who): \(what)"
        rules.removeAll { $0.pattern == pattern && $0.incoming == !t.isOut && $0.near == near }
        rules.insert(Rule(pattern: pattern, near: near, incoming: !t.isOut, category: t.category, billId: t.billId,
                          label: t.label, text: text), at: 0)
    }

    /// Troca a categoria de um lançamento e, se pedido, dos outros da mesma loja.
    public mutating func recategorize(_ id: String, to category: Category, alsoSimilar: Bool) {
        guard let i = transactions.firstIndex(where: { $0.id == id }) else { return }
        transactions[i].category = category
        transactions[i].edited = true
        transactions[i].question = nil
        guard alsoSimilar else { return }
        let title = transactions[i].title
        for j in transactions.indices where transactions[j].title == title && !transactions[j].edited && transactions[j].billId == nil {
            transactions[j].category = category
        }
        learn(from: transactions[i])
    }
}
