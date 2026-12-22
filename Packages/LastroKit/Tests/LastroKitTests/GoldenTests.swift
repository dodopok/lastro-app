import Foundation
import Testing
@testable import LastroKit

/// A web tem estas mesmas contas em JavaScript (`web/public/kit.js`). As duas são conferidas contra `golden.json`.
/// Mudou uma conta de propósito? Rode com GOLDEN=/caminho/golden.json para gerar o arquivo de novo.
@Suite struct GoldenTests {
    struct Golden: Codable, Equatable {
        var cases: [Case]
        var notices: [String: String]
        var names: [String: String]
    }

    struct Case: Codable, Equatable {
        var today: Day
        var data: AppData
        var lines: [String]
        /// O que cada lançamento vira quando entra de novo do zero.
        var understood: [String]
        var questions: Int
    }

    static let notices = [
        "Compra aprovada no débito: R$ 72,57 em IFD*CANTINA DA PRACA", "Compra aprovada: R$ 72,57 em IFD*CANTINA",
        "Pix recebido: Ana Souza enviou R$ 80,00 para você", "Você recebeu um Pix de R$ 1.250,00 de JOAO DA SILVA em 21/12",
        "Pix enviado de R$ 35,00 para Maria Clara às 10:21", "Compra de R$ 19,90 no cartão final 1234, em PADARIA ESTRELA, dia 21/12",
        "Compra recusada: R$ 10,00", "Sua fatura fechou em R$ 900,00", "Estorno de R$ 45,00 de LOJA X no cartão final 9876",
        "Pagamento de R$ 129,90 realizado para TELEFONICA BRASIL", "Seu código é 123456", "Compra aprovada R$ 12,00 UBER *TRIP",
    ]
    static let names = [
        "PIX ENVIADO MARCOS PAULO REIS", "IFD*DROGARIA SAO LUIZ LTDA", "PAG BOLETO CONDOMINIO SOL 21/12", "COMPRA DEBITO PÃO DE AÇÚCAR 12",
        "METRO SP", "HIPERMETRO", "PADARIA DO ZE LTDA", "PAY *LOJA DA ESQUINA", "IFOOD *12.345.678 FULANO", "RSCSS SUPERMERCADO BOM",
    ]

    static func snapshot(_ d: AppData, today: Day) -> [String] {
        let e = Engine(d, today: today)
        var out: [String] = []
        func add(_ k: String, _ v: Any) { out.append("\(k)=\(v)") }
        for c in e.cycles { add("mes", "\(c.key) \(c.start.iso) \(c.end.iso) \(c.received)") }
        add("saldo", e.balance.cents)
        add("hoje", "\(e.safe.perDay.cents) \(e.safe.reason) \(e.safe.openBills.cents) \(e.daysToNext)")
        add("base", e.averageBase.map(\.key).joined(separator: ","))
        for c in e.withData {
            add("dias \(c.key)", e.balances(in: c).map { "\($0.cents)" }.joined(separator: ","))
            add("resumo \(c.key)", "\(e.flexSpent(in: c).cents) \(e.received(in: c).cents) \(e.open(in: c).map(\.id).joined(separator: ","))")
            for l in e.lines(in: c) { add("linha \(c.key)", "\(l.category.rawValue) \(l.spent.cents) \(l.reference.cents) \(l.isLimit)") }
        }
        for o in 0...3 {
            let c = e.cycle(o), f = e.forecast(c)
            add("previsao \(c.key)", "\(f.income.cents) \(f.bills.cents) \(f.limits.cents) \(f.extras.cents) \(f.left.cents)")
            for i in d.incomes { add("paga \(c.key)", "\(i.id) \(e.payday(of: i, in: c).iso) \(e.received(i, in: c).cents)") }
        }
        for c in d.cards {
            guard let i = e.invoice(of: c) else { continue }
            add("fatura \(c.id)", "\(i.closes.iso) \(i.due.iso) \(i.total.cents) \(e.committed(of: c).map { "\($0.cents)" }.joined(separator: ","))")
        }
        for (v, n) in [(20_000, 1), (150_000, 3), (900_000, 12), (2_500_000, 10)] {
            let p = e.canBuy(Money(cents: v), installments: n)
            add("compra \(v)x\(n)", "\(p.verdict) \(p.installment.cents) \(p.months.map { "\($0.with.cents)" }.joined(separator: ","))")
        }
        for b in d.bills where b.hasItems {
            let t = e.tab(of: b)
            add("parcelas \(b.id)", "\(t.left.cents) \(t.end ?? "-") \(t.from) \(t.total.cents) \(t.difference.cents) \(t.items.map { "\($0.done)" }.joined(separator: ",")) \(t.months.map { "\($0.amount.cents)" }.joined(separator: ","))")
        }
        for o in 0...3 {
            let c = e.cycle(o)
            add("paga com \(c.key)", e.bills(in: c).map { "\($0.id):\(e.payer(of: $0, in: c)?.id ?? "-")" }.joined(separator: ","))
        }
        for o in -1...2 {
            let c = e.cycle(o)
            add("vence \(c.key)", d.bills.map { "\($0.id):\(e.dueDate(of: $0, in: c)?.iso ?? "-"):\(describe(e.state(of: $0, in: c)))" }.joined(separator: ","))
        }
        add("ficou", e.carried.map { "\($0.cycle.key) \($0.bills.map(\.id).joined(separator: ","))" } ?? "-")
        add("sem dono", e.unclaimed.map { "\($0.pattern) \($0.list.count) \($0.total.cents)" }.joined(separator: ","))
        add("cai", d.incomes.map { i in let x = e.due(i); return "\(i.id):\(x.cycle.key):\(x.amount.cents):\(x.gap)" }.joined(separator: ","))
        add("mudou", d.incomes.map { "\(e.drift(of: $0)?.cents ?? 0)" }.joined(separator: ","))
        for a in e.alerts { add("alerta", "\(a.id) | \(a.title) | \(a.body)") }
        for a in e.advice { add("conselho", "\(a.title) | \(a.body) | \(a.impact.cents)") }
        add("cabe", (0...3).map { e.fitLimits(e.cycle($0)).map { l in Category.flexible.map { "\(l[$0]!.cents)" }.joined(separator: ",") } ?? "-" }.joined(separator: " "))
        add("perguntas", "\(e.questions.count) \(e.understood)")
        return out
    }

    static func describe(_ s: Engine.BillState) -> String {
        switch s {
        case .paid(let m, let day): "paid \(m.cents) \(day?.iso ?? "-")"
        case .skipped: "skipped"
        case .open: "open"
        }
    }

    static func describe(_ t: Transaction, _ all: [String: Transaction]) -> String {
        let label: String = switch t.label {
        case nil: "-"
        case .mesada: "mesada"
        case .casa: "casa"
        case .fatura(let c): "fatura:\(c)"
        }
        let question: String = switch t.question {
        case nil, .split: "-"
        case .bill(let b): "bill:\(b)"
        case .incomeChange: "incomeChange"
        case .partnerPix: "partnerPix"
        case .incoming: "incoming"
        case .outgoing: "outgoing"
        }
        let pair = t.refundPairId.flatMap { all[$0]?.providerId } ?? "-"
        return [t.providerId ?? "-", t.day.iso, "\(t.amount.cents)", t.title, t.category.rawValue, t.billId ?? "-", t.incomeId ?? "-", label, question, pair].joined(separator: "|")
    }

    static func replay(_ d: AppData) -> ([String], Int) {
        var x = d
        x.transactions = []
        x.ingest(d.transactions.map {
            BankEntry(providerId: $0.providerId, accountId: $0.accountId, cardId: $0.cardId, day: $0.day, amount: $0.amount, raw: $0.raw,
                      source: $0.source, installment: $0.installment, installments: $0.installments, createdAt: $0.createdAt)
        })
        let all = Dictionary(uniqueKeysWithValues: x.transactions.map { ($0.id, $0) })
        return (x.transactions.map { describe($0, all) }.sorted(), x.transactions.filter { $0.question != nil }.count)
    }

    /// Aumento, troca de emprego, entrada que varia e uma dívida em parcelas.
    static func change(_ d: inout AppData) {
        let main = d.settings.anchorIncomeId ?? d.incomes[0].id, i = d.incomes.firstIndex { $0.id == main }!
        d.incomes[i].changes = ["2027-01": d.incomes[i].amount + Money(cents: 50_000)]
        d.incomes[i].until = "2027-01"
        d.incomes.append(Income(id: "novo", name: "Salário novo", amount: Money(cents: 900_000), rule: .businessDay(5), matchers: ["EMPRESA NOVA"]))
        d.incomes[d.incomes.count - 1].from = "2027-02"
        d.incomes[d.incomes.count - 1].replaces = main
        d.incomes.append(Income(id: "app", name: "Meu app", amount: .zero, rule: .day(16), matchers: ["PAGADOR DE APPS"], tolerance: 0))
        d.incomes[d.incomes.count - 1].variable = true
        d.bills.append(Bill(id: "bia", name: "Bia", category: .dividas, amount: Money(cents: 45_000), incomeId: main, matchers: ["BIA PRADO"]))
        d.bills[d.bills.count - 1].dueDay = 24
        d.bills.append(Bill(id: "escola", name: "Escola", category: .casa, amount: Money(cents: 95_000), incomeId: main))
        d.bills[d.bills.count - 1].dueDay = 5
        d.bills.append(Bill(id: "curso", name: "Curso", category: .casa, amount: Money(cents: 1_500_000), incomeId: main))
        d.bills[d.bills.count - 1].dueDay = 25
        d.setItems([.init(id: "g", title: "Geladeira", amount: Money(cents: 25_000), count: 4, first: "2026-11"),
                    .init(id: "s", title: "Streaming", amount: Money(cents: 2_190), count: nil, first: "2026-10")], of: "bia", from: "2026-11")
        func entry(_ id: String, _ day: Day, _ cents: Int, _ raw: String) -> BankEntry {
            BankEntry(providerId: id, day: day, amount: Money(cents: cents), raw: raw, source: .banco, createdAt: Date(timeIntervalSince1970: 1_790_000_000))
        }
        d.ingest([entry("m1", Day(2026, 11, 12), -27_190, "PIX ENVIADO BIA PRADO"), entry("m2", Day(2026, 12, 2), -20_000, "PIX ENVIADO BIA PRADO"),
                  entry("m3", Day(2026, 12, 16), 31_500, "TED RECEBIDA PAGADOR DE APPS"), entry("m4", Day(2026, 11, 20), 30_000, "PIX RECEBIDO CAIO MOTA"),
                  entry("m5", Day(2026, 12, 20), 30_000, "PIX RECEBIDO CAIO MOTA"),
                  entry("m6", Day(2026, 12, 18), -60_000, "RENEGOCIACAO BANCO"), entry("m7", Day(2026, 12, 18), -9_000, "IFD*AMERICANAS S.A")])
    }

    /// O salário cai dias antes do previsto, com contas de dezembro ainda por vencer.
    static func early(_ d: inout AppData) {
        let main = d.incomes.first { $0.id == d.settings.anchorIncomeId } ?? d.incomes[0]
        d.bills.append(Bill(id: "seguro", name: "Seguro", category: .casa, amount: Money(cents: 12_345), incomeId: main.id, matchers: ["SEGURADORA LUA"]))
        d.bills[d.bills.count - 1].dueDay = 24
        d.ingest([(-12_345, "PAG BOLETO SEGURADORA LUA"), (main.amount.cents, "TED RECEBIDA \(main.matchers[0])")].enumerated().map { n, x in
            BankEntry(providerId: "e\(n)", day: Day(2026, 12, 23), amount: Money(cents: x.0), raw: x.1, source: .banco, createdAt: Date(timeIntervalSince1970: 1_790_000_000))
        })
    }

    static func make() -> Golden {
        let days = [(Day(2026, 12, 21), false, false), (Day(2027, 1, 4), false, false), (Day(2026, 7, 15), false, false), (Day(2026, 12, 22), true, false),
                    (Day(2026, 12, 24), true, true)]
        let cases = days.map { today, changed, soon in
            var d = DemoData.make(today: today)
            if changed { change(&d) }
            if soon { early(&d) }
            // Os ids nascem aleatórios. Aqui precisam ser sempre os mesmos.
            let ids = Dictionary(uniqueKeysWithValues: d.transactions.map { ($0.id, $0.providerId ?? $0.id) })
            for i in d.transactions.indices {
                d.transactions[i].id = ids[d.transactions[i].id]!
                d.transactions[i].refundPairId = d.transactions[i].refundPairId.flatMap { ids[$0] }
            }
            // A pergunta da vaquinha cai no menor id sorteado.
            let split = d.transactions.filter { $0.raw.contains("AMIGO") }.map(\.id).sorted()
            for i in d.transactions.indices where split.contains(d.transactions[i].id) {
                d.transactions[i].question = d.transactions[i].id == split[0] ? .split(count: split.count) : nil
            }
            d.rules[0].id = "regra"
            for k in d.plans.keys { for i in d.plans[k]!.extras.indices { d.plans[k]!.extras[i].id = "extra-\(i)" } }
            d.transactions.sort { ($0.day, $0.createdAt, $0.id) > ($1.day, $1.createdAt, $1.id) }
            let (understood, questions) = replay(d)
            return Case(today: today, data: d, lines: snapshot(d, today: today), understood: understood, questions: questions)
        }
        let read = Dictionary(uniqueKeysWithValues: notices.map { t in
            (t, NoticeParser.parse(t).map { "\($0.kind) \($0.signed.cents) \($0.party) \($0.cardHint ?? "-")" } ?? "nada")
        })
        let hits = Dictionary(uniqueKeysWithValues: names.map { n in
            let h = Merchants.identify(n)
            return (n, "\(h.title) \(h.category?.rawValue ?? "-")")
        })
        return Golden(cases: cases, notices: read, names: hits)
    }

    @Test func sameAsTheSavedNumbers() throws {
        let now = Self.make()
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .iso8601
        if let path = ProcessInfo.processInfo.environment["GOLDEN"] { try e.encode(now).write(to: URL(filePath: path)) }
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "golden.json")
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let saved = try d.decode(Golden.self, from: Data(contentsOf: file))
        for (a, b) in zip(now.cases, saved.cases) {
            #expect(a.lines == b.lines)
            #expect(a.understood == b.understood)
        }
        #expect(now == saved)
    }
}
