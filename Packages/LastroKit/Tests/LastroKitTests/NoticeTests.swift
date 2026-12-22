import Foundation
import Testing
@testable import LastroKit

@Suite("Avisos do banco")
struct NoticeTests {
    @Test(arguments: [
        ("Compra aprovada no cartão final 1234, valor R$ 72,57 em IFD*CANTINA em 21/12 às 20:41.", -7257, "IFD*CANTINA"),
        ("Itaú: compra no débito de R$ 1.250,00 em LOJA CENTRAL.", -125_000, "LOJA CENTRAL"),
        ("Você fez um Pix de R$ 50,00 para Marcos Reis", -5000, "Marcos Reis"),
        ("Pix enviado! R$ 12 para PADARIA ESTRELA", -1200, "PADARIA ESTRELA"),
        ("Você recebeu um Pix de R$ 300,00 de Ana Souza.", 30_000, "Ana Souza"),
        ("Compra de R$ 25,90 APROVADA em UBER *TRIP para o cartão com final 9876", -2590, "UBER *TRIP"),
        ("Estorno de R$ 40,00 em AMAZON BR", 4000, "AMAZON BR"),
        ("Compra aprovada: R$ 72,57 em IFD*CANTINA", -7257, "IFD*CANTINA"),
        ("Pix recebido: Ana Souza enviou R$ 80,00 para você", 8000, "Ana Souza"),
    ])
    func le(_ text: String, _ cents: Int, _ party: String) throws {
        let n = try #require(NoticeParser.parse(text))
        #expect(n.signed.cents == cents)
        #expect(n.party == party)
    }

    @Test(arguments: [
        "Seu código é 123456. Não compartilhe.", "Compra de R$ 90,00 recusada em LOJA X", "Sua fatura fechou em R$ 1.200,00",
        "Empréstimo de até R$ 5.000,00 para você", "Pix de R$ 30,00 agendado para amanhã", "Bom dia! Veja as novidades",
    ])
    func ignora(_ text: String) { #expect(NoticeParser.parse(text) == nil) }

    @Test func avisoViraGastoEBancoConfirmaSemRepetir() {
        var d = AppData()
        let at = Day(2026, 12, 21).date(hour: 20)
        let t = d.register(notice: "Compra no débito de R$ 72,57 em IFD*CANTINA", at: at)
        #expect(t?.category == .delivery)
        let r = d.ingest([BankEntry(providerId: "p1", accountId: "c", day: Day(2026, 12, 22), amount: Money(cents: -7257),
                                    raw: "IFD*CANTINA", source: .banco)])
        #expect(r.confirmed == 1 && r.added == 0)
        #expect(d.transactions.count == 1)
        #expect(d.transactions[0].source == .banco)
        #expect(d.transactions[0].providerId == "p1")
    }

    @Test func applePayEAvisoSaoAMesmaCompra() {
        var d = AppData()
        let at = Day(2026, 12, 21).date(hour: 20)
        d.register(applePay: Money(cents: 1890), merchant: "Padaria Estrela", card: "Nubank", at: at)
        d.register(notice: "Compra de R$ 18,90 em PADARIA ESTRELA", at: at.addingTimeInterval(40))
        #expect(d.transactions.count == 1)
        #expect(d.notices.map(\.outcome) == [.repetido, .anotado])
        // Uma hora depois é outra compra.
        d.register(notice: "Compra de R$ 18,90 em PADARIA ESTRELA", at: at.addingTimeInterval(3600))
        #expect(d.transactions.count == 2)
    }
}
