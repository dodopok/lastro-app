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
            if let i = twin(of: e, excluding: taken) {
                taken.insert(transactions[i].id)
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

        // 1. O que a pessoa já ensinou.
        if let r = rules.first(where: { r in
            r.incoming == !out && Norm.matches(e.raw, [r.pattern]) && (r.near.map { near(value, $0, 15) } ?? true)
        }) {
            t.category = r.category
            t.billId = r.billId
            t.label = r.label
            if let b = bills.first(where: { $0.id == r.billId }) { t.title = b.name }
            return t
        }

        // 2. Salários e outras entradas esperadas.
        if !out, let i = incomes.first(where: { inc in
            Norm.matches(e.raw, inc.matchers) && (inc.tolerance == 0 || near(value, inc.amount, inc.tolerance) || isWithExtra(value, inc))
        }) {
            t.title = i.name
            t.category = .renda
            t.incomeId = i.id
            return t
        }

        // 3. Contas fixas.
        if out, e.cardId == nil {
            let candidates = bills.filter { Norm.matches(e.raw, $0.matchers) }
            if let b = candidates.min(by: { distance(value, $0.amount) < distance(value, $1.amount) }) {
                if near(value, b.amount, 35) {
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

    private func isWithExtra(_ value: Money, _ i: Income) -> Bool {
        i.extras.values.contains { near(value, i.amount + $0.amount, 15) }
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
                                remember: Bool = false) {
        guard let i = transactions.firstIndex(where: { $0.id == id }) else { return }
        let question = transactions[i].question
        var targets = [i]
        if case .split = question {
            let t = transactions[i]
            targets = transactions.indices.filter {
                transactions[$0].day == t.day && transactions[$0].amount == t.amount && transactions[$0].category == t.category
            }
        }
        for j in targets {
            if let category { transactions[j].category = category }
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
        if remember { learn(from: transactions[i]) }
    }

    /// Guarda a escolha como regra. Uma regra nova sobre o mesmo nome troca a antiga.
    public mutating func learn(from t: Transaction) {
        let isPartner = partner.map { Norm.matches(t.raw, $0.matchers) } ?? false
        let pattern = Norm.key(Merchants.clean(t.raw))
        guard pattern.count >= 3 else { return }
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
