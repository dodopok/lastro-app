import Foundation

/// Dados inventados para conhecer o app, para os testes e para as fotos das telas.
public enum DemoData {
    public static func make(today: Day) -> AppData {
        var d = AppData()
        d.settings = Settings(name: "Rafa", ownMatchers: ["RAFAEL MOTTA"], onboarded: true, anchorIncomeId: "aurora")
        d.incomes = [
            Income(id: "aurora", name: "Salário da Aurora", amount: Money(reais: 7_800), rule: .businessDayFromEnd(2), matchers: ["AURORA TECNOLOGIA"]),
            Income(id: "norte", name: "Salário da Norte", amount: Money(reais: 5_200), rule: .businessDay(1), matchers: ["NORTE CONSULTORIA"]),
            Income(id: "vr", name: "Vale-refeição", amount: Money(reais: 800), rule: .businessDayFromEnd(1), matchers: ["VALE BENEFICIOS"]),
            Income(id: "ads", name: "Anúncios do site", amount: Money(reais: 420), rule: .day(16), matchers: ["GOOGLE BRASIL"], enabled: false, note: "Média do banco"),
        ]
        d.cards = [Card(id: "roxo", name: "Nubank", closingDay: 26, dueDay: 4, cap: Money(reais: 1_500), matchers: ["NU PAGAMENTOS"]),
                   Card(id: "azul", name: "Itaú", closingDay: 20, dueDay: 1, cap: Money(reais: 1_800), matchers: ["ITAUCARD"])]
        d.partner = Partner(name: "Bia", matchers: ["BEATRIZ LIMA"], allowanceBillId: "mesada")
        d.bills = [
            Bill(id: "aluguel", name: "Aluguel", category: .casa, amount: Money(reais: 2_400), incomeId: "aurora", matchers: ["QUINTOANDAR"]),
            Bill(id: "mesada", name: "Mesada da Bia", category: .parceiro, amount: Money(reais: 600), incomeId: "aurora", matchers: ["BEATRIZ LIMA"]),
            Bill(id: "carro", name: "Carro", category: .dividas, amount: Money(reais: 980), incomeId: "aurora", matchers: ["FINANCEIRA AUTO"], debtLeft: Money(reais: 11_760)),
            Bill(id: "internet", name: "Internet", category: .casa, amount: Money(reais: 129.9), incomeId: "aurora", matchers: ["TELEFONICA"]),
            Bill(id: "luz", name: "Luz", category: .casa, amount: Money(reais: 140), incomeId: "aurora", matchers: ["ENEL"]),
            Bill(id: "agua", name: "Água", category: .casa, amount: Money(reais: 82), incomeId: "aurora", matchers: ["SABESP"]),
            Bill(id: "fnu", name: "Fatura do Nubank", category: .dividas, amount: Money(reais: 1_200), incomeId: "norte", cardId: "roxo"),
            Bill(id: "fit", name: "Fatura do Itaú", category: .dividas, amount: Money(reais: 1_100), incomeId: "norte", cardId: "azul"),
            Bill(id: "academia", name: "Academia", category: .saude, amount: Money(reais: 119.9), incomeId: "norte", matchers: ["SMARTFIT"]),
        ]
        d.rules = [Rule(pattern: "PIX MARKETPLACE", category: .compras, text: "Pix Marketplace: Compras")]

        let cal = Engine(d, today: today)
        var id = 0
        var entries: [BankEntry] = []
        func add(_ day: Day, _ reais: Double, _ raw: String, card: String? = nil, parcel: (Int, Int)? = nil) {
            guard day <= today else { return }
            id += 1
            entries.append(BankEntry(providerId: "demo-\(id)", cardId: card, day: day, amount: Money(reais: reais), raw: raw, source: .banco,
                                     installment: parcel?.0, installments: parcel?.1))
        }
        let stores: [(String, Double)] = [
            ("IFD*CANTINA DA PRACA", -68.4), ("UBER *TRIP", -21.9), ("SUPERMERCADO BOM DIA", -187.35), ("IFD*TEMPERO DE CASA", -54.7),
            ("PADARIA ESTRELA", -23.8), ("99 TECNOLOGIA", -17.6), ("IFD*SUSHI DO PORTO", -112.9), ("DROGASIL 114", -46.2),
            ("AMAZON BR", -89.9), ("UBER *TRIP", -32.4), ("CINEMARK", -76), ("IFD*BURGER DA VILA", -61.3), ("SACOLAO DA FEIRA", -58.25),
        ]
        for offset in -3...0 {
            let c = cal.cycle(offset)
            add(c.start, 7_800, "PIX RECEBIDO AURORA TECNOLOGIA LTDA")
            add(c.start, -2_400, "PAGAMENTO QUINTOANDAR")
            add(c.start, -600, "PIX ENVIADO BEATRIZ LIMA")
            add(c.start, -980, "FINANCEIRA AUTO SA")
            add(c.start.adding(days: 1), 800, "PIX RECEBIDO VALE BENEFICIOS")
            add(c.start.adding(days: 1), -129.9, "TELEFONICA BRASIL")
            add(c.start.adding(days: 1), -138.4 - Double(offset) * 3, "ENEL DISTRIBUICAO")
            add(c.start.adding(days: 1), -81.6, "SABESP")
            let norte = cal.payday(of: d.incomes[1], in: c)
            add(norte, 5_200, "PIX RECEBIDO NORTE CONSULTORIA")
            add(norte, -1_200, "PIX ENVIADO NU PAGAMENTOS")
            add(norte, -1_100, "PAGAMENTO ITAUCARD")
            add(norte, -119.9, "SMARTFIT")
            for n in 0..<(c.length * 5 / 2) {
                let s = stores[(n * 5 + offset + 13) % stores.count]
                add(c.start.adding(days: n * 2 / 5), (s.1 * (1.18 + Double((n * 7 + offset + 3) % 5) * 0.12) * 100).rounded() / 100, s.0)
            }
            add(c.start.adding(days: 9), -189.9, "KOIN ADMINISTRADORA")
            for (n, s) in stores.enumerated() where n % 2 == 0 {
                add(c.start.adding(days: 2 + n * 2), s.1 * 1.3, s.0, card: "roxo")
            }
        }
        add(today.adding(days: -9), -240, "LOJA DE MOVEIS LAR", card: "roxo", parcel: (2, 6))
        add(today.adding(days: -4), -350, "PIX ENVIADO BEATRIZ LIMA")
        add(today.adding(days: -3), -180, "PIX ENVIADO MARCOS PAULO REIS")
        for n in 0..<4 { add(today.adding(days: -2), 40, "PIX RECEBIDO AMIGO \(["ANA", "LEO", "IVO", "CAU"][n])") }
        add(today.adding(days: -1), 260, "PIX RECEBIDO SERVICOS DIGITAIS SA")

        d.ingest(entries)
        d.accounts = [BankAccount(id: "conta", name: "Itaú", kind: .conta, balance: Money(reais: 1_284.36), balanceAt: today.date(hour: 8))]
        let e = Engine(d, today: today), next = e.next
        for c in Category.flexible { d.limits[c.rawValue] = Money(cents: e.average(c).cents / 5_000 * 5_000) }
        d.settings.limitsFrom = next.start
        d.incomes[0].extras[next.key] = .init(amount: Money(reais: 2_600), reason: "13º proporcional")
        d.plans[next.key] = MonthPlan(extras: [
            .init(name: "Imposto", amount: .zero, note: "No ano passado foram R$ 640", suggested: Money(reais: 640)),
        ])
        for c in e.withData.suffix(3) { d.forecasts[c.key] = Money(reais: 1_900) }
        for k in d.transactions.indices { d.transactions[k].createdAt = d.transactions[k].day.date(hour: 7) }
        return d
    }
}
