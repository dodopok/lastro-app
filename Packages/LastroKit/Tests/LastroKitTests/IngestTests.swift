import Foundation
import Testing
@testable import LastroKit

private func entry(_ id: String?, _ day: Day, _ reais: Double, _ raw: String, card: String? = nil, source: Source = .banco) -> BankEntry {
    BankEntry(providerId: id, cardId: card, day: day, amount: Money(reais: reais), raw: raw, source: source)
}

private func base() -> AppData {
    var d = AppData()
    d.settings.ownMatchers = ["RAFAEL MOTTA"]
    d.settings.anchorIncomeId = "s"
    d.incomes = [Income(id: "s", name: "Salário", amount: Money(reais: 5000), rule: .businessDayFromEnd(2), matchers: ["AURORA"])]
    d.cards = [Card(id: "nu", name: "Nubank", matchers: ["NU PAGAMENTOS"])]
    d.partner = Partner(name: "Bia", matchers: ["BEATRIZ LIMA"], allowanceBillId: "m")
    d.bills = [Bill(id: "m", name: "Mesada", category: .parceiro, amount: Money(reais: 600), matchers: ["BEATRIZ LIMA"]),
               Bill(id: "a", name: "Aluguel", category: .casa, amount: Money(reais: 2000), matchers: ["QUINTOANDAR"])]
    return d
}

@Suite("Entrada de lançamentos")
struct IngestTests {
    let day = Day(2026, 12, 10)

    @Test func naoRepete() {
        var d = base()
        let e = [entry("1", day, -20, "UBER *TRIP"), entry("2", day, -20, "UBER *TRIP")]
        #expect(d.ingest(e).added == 2)
        #expect(d.ingest(e).added == 0)
        #expect(d.transactions.count == 2)
    }

    @Test func extratoImportadoEBancoSeEncontram() {
        var d = base()
        d.ingest([entry(nil, day, -33.5, "PADARIA X", source: .arquivo), entry(nil, day, -33.5, "PADARIA X", source: .arquivo)])
        #expect(d.transactions.count == 2)
        let r = d.ingest([entry("1", day, -33.5, "PADARIA X"), entry("2", day, -33.5, "PADARIA X"), entry("3", day, -33.5, "PADARIA X")])
        #expect(r.confirmed == 2 && r.added == 1)
    }

    @Test func recebiAntesDoBanco() {
        var d = base()
        d.accounts = [BankAccount(id: "c", name: "Conta", kind: .conta, balance: Money(reais: 100), balanceAt: Day(2026, 12, 28).date(hour: 8))]
        let hoje = Day(2026, 12, 29), at = hoje.date(hour: 10)
        #expect(d.receive(Money(reais: 5000), incomeId: "s", day: hoje, at: at) != nil)
        #expect(d.receive(Money(reais: 5000), incomeId: "s", day: hoje, at: at) == nil)
        #expect(d.noted(incomeId: "s", amount: Money(reais: 5100), day: hoje)?.same == false)
        let e = Engine(d, today: hoje)
        #expect(e.balance == Money(reais: 5100) && e.current.key == "2027-01" && e.current.received)
        // O banco mostra outro valor, depois do fim de semana: junta e corrige.
        let r = d.ingest([entry("1", Day(2027, 1, 2), 5123.45, "PIX RECEBIDO AURORA LTDA")])
        #expect(r.confirmed == 1 && r.added == 0 && d.transactions.count == 1)
        let t = d.transactions[0]
        #expect(t.amount == Money(reais: 5123.45) && t.providerId == "1" && t.incomeId == "s" && !t.isByHand)
        // Um segundo depósito é outro dinheiro.
        #expect(d.ingest([entry("2", Day(2027, 1, 2), 900, "PIX RECEBIDO AURORA LTDA")]).added == 1)
    }

    @Test func recebiDeQuemPagaDuasEntradas() {
        var d = base()
        d.incomes.append(Income(id: "b", name: "Bico", amount: Money(reais: 1000), rule: .businessDayFromEnd(1), matchers: ["AURORA"]))
        let dia = Day(2026, 12, 29)
        d.receive(Money(reais: 5000), incomeId: "s", day: dia, at: dia.date(hour: 10))
        d.receive(Money(reais: 80), incomeId: nil, name: "Venda", day: dia, at: dia.date(hour: 10))
        #expect(d.ingest([entry("1", dia, 1000, "PIX RECEBIDO AURORA LTDA"), entry("2", dia, 5010, "PIX RECEBIDO AURORA LTDA"), entry("3", dia, 80, "PIX RECEBIDO FULANO")]).added == 1)
        #expect(d.transactions.first { $0.providerId == "2" }?.incomeId == "s")
        #expect(d.transactions.first { $0.providerId == "1" }?.incomeId == "b")
        #expect(d.transactions.first { $0.providerId == "3" }?.title == "Venda")
    }

    @Test func reconheceSalarioContaEFatura() {
        var d = base()
        d.ingest([entry("1", day, 5000, "PIX RECEBIDO AURORA LTDA"), entry("2", day, -1990, "QUINTOANDAR"),
                  entry("3", day, -900, "PIX ENVIADO NU PAGAMENTOS"), entry("4", day, -300, "PIX ENVIADO RAFAEL MOTTA")])
        func t(_ id: String) -> Transaction { d.transactions.first { $0.providerId == id }! }
        #expect(t("1").incomeId == "s")
        #expect(t("2").billId == "a")
        #expect(t("3").category == .fatura && !t("3").counts)
        #expect(t("4").category == .proprias && !t("4").counts)
    }

    @Test func mesadaPeloValorEORestoVirapergunta() {
        var d = base()
        d.ingest([entry("1", day, -600, "PIX ENVIADO BEATRIZ LIMA"), entry("2", day, -1500, "PIX ENVIADO BEATRIZ LIMA")])
        #expect(d.transactions.first { $0.providerId == "1" }?.label == .mesada)
        let q = d.transactions.first { $0.providerId == "2" }!
        #expect(q.question == .partnerPix)
        d.answer(q.id, label: .fatura(cardId: "nu"), remember: true)
        d.ingest([entry("3", day.adding(days: 30), -1520, "PIX ENVIADO BEATRIZ LIMA")])
        let learned = d.transactions.first { $0.providerId == "3" }!
        #expect(learned.label == .fatura(cardId: "nu") && learned.question == nil && !learned.counts)
    }

    @Test func estornoSomeComACompra() {
        var d = base()
        d.ingest([entry("1", day, -99.9, "AMAZON BR"), entry("2", day.adding(days: 3), 99.9, "ESTORNO AMAZON BR")])
        #expect(d.transactions.allSatisfy { !$0.counts })
    }

    @Test func vaquinhaEhUmaPerguntaSo() {
        var d = base()
        d.ingest((0..<5).map { entry("\($0)", day, 37, "PIX RECEBIDO AMIGO \($0)") })
        let q = d.transactions.filter { $0.question != nil }
        #expect(q.count == 1)
        #expect(q.first?.question == .split(count: 5))
        d.answer(q[0].id, category: .proprias)
        #expect(d.transactions.allSatisfy { $0.category == .proprias && $0.question == nil })
    }

    @Test func aPessoaMandaNaCategoria() {
        var d = base()
        d.ingest([entry("1", day, -50, "COMPRA BANCA DO ZE"), entry("2", day, -70, "COMPRA BANCA DO ZE")])
        d.recategorize(d.transactions[0].id, to: .lazer, alsoSimilar: true)
        #expect(d.transactions.allSatisfy { $0.category == .lazer })
        d.ingest([entry("3", day.adding(days: 2), -45, "COMPRA BANCA DO ZE")])
        #expect(d.transactions.allSatisfy { $0.category == .lazer })
    }

    @Test func ofx() {
        let text = """
        <OFX><STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261210120000[-3:BRT]<TRNAMT>-72.57<FITID>77<MEMO>IFD*CANTINA</STMTTRN>
        <STMTTRN><TRNTYPE>CREDIT</TRNTYPE><DTPOSTED>20261211</DTPOSTED><TRNAMT>1000.00</TRNAMT><MEMO>TED RECEBIDA</MEMO></STMTTRN>
        <LEDGERBAL><BALAMT>44.94<DTASOF>20261221</LEDGERBAL></OFX>
        """
        let e = OFX.parse(text)
        #expect(e.map(\.amount.cents) == [-7257, 100_000])
        #expect(e[0].raw == "IFD*CANTINA" && e[0].day == day)
        #expect(OFX.balance(text) == Money(cents: 4494))
    }

    @Test func csvDeFatura() {
        let e = CSVStatement.parse("date,title,amount\n2026-12-01,\"Loja, a boa\",129.90\n2026-12-02,Uber,18.5", cardId: "nu")
        #expect(e.map(\.amount.cents) == [-12_990, -1850])
        #expect(e[0].raw == "Loja, a boa")
        #expect(CSVStatement.parse("Data;Lançamento;Valor (R$)\n10/12/2026;PADARIA;-1.234,56").first?.amount == Money(cents: -123_456))
    }

    @Test func pluggy() throws {
        let json = """
        {"results":[{"id":"t1","description":"PIX TRANSF","amount":-600,"date":"2026-12-10T15:00:00.000Z","type":"DEBIT","status":"POSTED",
        "paymentData":{"payer":null,"receiver":{"name":"Beatriz Lima"}},"accountId":"a"},
        {"id":"t2","description":"LOJA","amount":240,"date":"2026-12-10T00:00:00.000Z","type":"DEBIT","status":"POSTED",
        "creditCardMetadata":{"installmentNumber":2,"totalInstallments":6}},
        {"id":"t3","description":"X","amount":10,"date":"2026-12-10","type":"DEBIT","status":"PENDING"}],"next":null}
        """
        let page = try JSONDecoder().decode(Pluggy.Page<Pluggy.Tx>.self, from: Data(json.utf8))
        let e = page.results.compactMap { $0.entry(accountId: "a", cardId: nil) }
        #expect(e.count == 2)
        #expect(e[0].raw == "PIX TRANSF Beatriz Lima" && e[0].amount == Money(reais: -600))
        #expect(e[1].amount == Money(reais: -240) && e[1].installments == 6)
    }

    @Test func arquivoIdaEVolta() throws {
        let d = DemoData.make(today: Day(2026, 12, 21))
        let back = try AppData.decode(d.encoded())
        #expect(back.transactions.count == d.transactions.count && back.bills == d.bills && back.incomes == d.incomes)
        #expect(try AppData.decode(Data("{}".utf8)).transactions.isEmpty)
    }
}
