import Foundation
import Testing
@testable import LastroKit

@Suite("Contas do mês")
struct EngineTests {
    let today = Day(2026, 12, 21)

    private func data() -> AppData {
        var d = AppData()
        d.settings.anchorIncomeId = "s"
        d.incomes = [Income(id: "s", name: "Salário", amount: Money(reais: 5000), rule: .businessDayFromEnd(2), matchers: ["AURORA"])]
        d.bills = [Bill(id: "a", name: "Aluguel", category: .casa, amount: Money(reais: 2000), matchers: ["QUINTOANDAR"])]
        d.ingest([BankEntry(providerId: "1", day: Day(2026, 11, 27), amount: Money(reais: 5000), raw: "AURORA", source: .banco),
                  BankEntry(providerId: "2", day: Day(2026, 11, 28), amount: Money(reais: -2000), raw: "QUINTOANDAR", source: .banco),
                  BankEntry(providerId: "3", day: Day(2026, 12, 5), amount: Money(reais: -600), raw: "IFD*X", source: .banco)])
        d.accounts = [BankAccount(id: "c", name: "Itaú", kind: .conta, balance: Money(reais: 800), balanceAt: Day(2026, 12, 21).date())]
        return d
    }

    @Test func mesComecaNoSalario() {
        let e = Engine(data(), today: today)
        #expect(e.current.start == Day(2026, 11, 27) && e.current.received)
        #expect(e.current.end == Day(2026, 12, 28))
        #expect(e.current.key == "2026-12" && e.next.key == "2027-01")
        #expect(e.next.start == Day(2026, 12, 29))
        #expect(e.daysToNext == 8)
    }

    @Test func mesesSemBuracoNemRepeticao() {
        for start in stride(from: Day(2026, 1, 1).ordinal, to: Day(2028, 1, 1).ordinal, by: 9) {
            let c = Engine(DemoData.make(today: Day(ordinal: start)), today: Day(ordinal: start)).cycles
            for (a, b) in zip(c, c.dropFirst()) { #expect(a.end.adding(days: 1) == b.start) }
            #expect(Set(c.map(\.key)).count == c.count)
        }
    }

    @Test func salarioAtrasadoNaoViraOMes() {
        let e = Engine(data(), today: Day(2026, 12, 30))
        #expect(e.current.key == "2026-12")
        var paid = data()
        paid.ingest([BankEntry(providerId: "9", day: Day(2026, 12, 30), amount: Money(reais: 5000), raw: "AURORA", source: .banco)])
        #expect(Engine(paid, today: Day(2026, 12, 30)).current.key == "2027-01")
    }

    @Test func podeGastarHoje() {
        #expect(Engine(data(), today: today).safe.perDay == Money(reais: 100))
        var d = data()
        d.bills.append(Bill(id: "b", name: "Luz", category: .casa, amount: Money(reais: 80)))
        #expect(Engine(d, today: today).safe.perDay == Money(reais: 90))
        d.limits = ["delivery": Money(reais: 640)]
        let s = Engine(d, today: today).safe
        #expect(s.perDay == Money(reais: 5) && s.reason == .limit)
        d.limits = ["delivery": Money(reais: 500)]
        #expect(Engine(d, today: today).safe.reason == .over)
    }

    @Test func dinheiroComDestinoNaoEntraNoDia() {
        var d = data()
        d.plans["2026-12"] = MonthPlan(extras: [.init(name: "IPVA", amount: Money(reais: 160))], reserve: Money(reais: 80))
        #expect(Engine(d, today: today).safe.perDay == Money(reais: 70))
        d.plans["2026-12"]?.reserveMoved = true
        #expect(Engine(d, today: today).safe.perDay == Money(reais: 80))
    }

    @Test func avisoDepoisDaLeituraMudaOSaldo() {
        var d = data()
        d.register(notice: "Compra no débito de R$ 100,00 em LOJA", at: Day(2026, 12, 21).date(hour: 20))
        #expect(Engine(d, today: today).balance == Money(reais: 700))
    }

    @Test func saldoDeCadaDia() {
        let b = Engine(data(), today: today).balances(in: Engine(data(), today: today).current)
        #expect(b.count == 25)
        #expect(b.first == Money(reais: 3400) && b.last == Money(reais: 800))
    }

    @Test func decimoTerceiroSoNoMesDele() {
        var d = data()
        d.incomes[0].extras["2027-01"] = .init(amount: Money(reais: 1000), reason: "13º")
        d.limits = ["delivery": Money(reais: 600)]
        let e = Engine(d, today: today)
        #expect(e.forecast(e.next).left == Money(reais: 3400))
        #expect(e.forecast(e.cycle(2)).left == Money(reais: 2400))
        #expect(e.advice.contains { $0.kind == .oneOff(incomeId: "s") })
    }

    @Test func possoComprar() {
        var d = data()
        d.limits = ["delivery": Money(reais: 2500)]
        let e = Engine(d, today: today) // sobram 500 por mês
        #expect(e.canBuy(Money(reais: 200), installments: 1).verdict == .fits)
        #expect(e.canBuy(Money(reais: 400), installments: 1).verdict == .tight)
        #expect(e.canBuy(Money(reais: 900), installments: 1).verdict == .no)
        #expect(e.canBuy(Money(reais: 900), installments: 3).verdict == .tight)
        #expect(e.canBuy(Money(reais: 900), installments: 10).months.count == 10)
    }

    @Test func faturaEParcelas() {
        var d = data()
        d.cards = [Card(id: "nu", name: "Nubank", closingDay: 26, dueDay: 4)]
        d.ingest([BankEntry(providerId: "c1", cardId: "nu", day: Day(2026, 12, 1), amount: Money(reais: -100), raw: "LOJA", source: .banco,
                            installment: 2, installments: 4),
                  BankEntry(providerId: "c2", cardId: "nu", day: Day(2026, 11, 20), amount: Money(reais: -70), raw: "LOJA", source: .banco)])
        let e = Engine(d, today: today), inv = e.invoice(of: d.cards[0])!
        #expect(inv.closes == Day(2026, 12, 26) && inv.due == Day(2027, 1, 4) && inv.total == Money(reais: 100))
        #expect(e.committed(of: d.cards[0]).map(\.cents) == [10_000, 10_000, 10_000, 0])
    }

    @Test func exemploFazSentido() {
        let d = DemoData.make(today: today), e = Engine(d, today: today)
        #expect(e.averageBase.count == 3)
        #expect(e.flexAverage.cents > 100_000)
        #expect(e.questions.count >= 3)
        #expect(!e.advice.isEmpty)
        #expect(e.open(in: e.current).isEmpty)
    }
}
