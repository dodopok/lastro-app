import Foundation

/// Respostas da API da Pluggy que o app usa, e a tradução para o Lastro.
public enum Pluggy {
    public struct Auth: Decodable, Sendable { public let apiKey: String }

    public struct Item: Decodable, Sendable {
        public struct Connector: Decodable, Sendable { public let name: String? }
        public let id: String
        public let status: String?
        public let connector: Connector?
        public let lastUpdatedAt: String?
        public let consentExpiresAt: String?

        public var bankItem: BankItem {
            BankItem(id: id, name: connector?.name ?? "Banco", status: status ?? "UPDATED",
                     updatedAt: lastUpdatedAt.flatMap(Pluggy.instant), consentExpiresAt: consentExpiresAt.flatMap(Pluggy.instant))
        }
    }

    public struct Page<T: Decodable & Sendable>: Decodable, Sendable {
        public let results: [T]
        /// "?accountId=…&after=…", para colar no endereço como veio. Nulo na última página.
        public let next: String?
    }

    public struct Account: Decodable, Sendable {
        public struct Credit: Decodable, Sendable {
            public let balanceCloseDate: String?
            public let balanceDueDate: String?
        }
        public let id: String
        public let itemId: String?
        public let type: String
        public let name: String?
        public let marketingName: String?
        public let number: String?
        public let balance: Double?
        public let creditData: Credit?

        public func bankAccount(itemId fallback: String, at: Date) -> BankAccount {
            let kind: BankAccount.Kind = type == "CREDIT" ? .cartao : .conta
            let label = marketingName ?? name ?? (kind == .cartao ? "Cartão" : "Conta")
            let last4 = String((number ?? "").filter(\.isNumber).suffix(4))
            return BankAccount(id: id, itemId: itemId ?? fallback,
                               name: kind == .cartao && last4.count == 4 ? "\(label), final \(last4)" : label,
                               kind: kind, balance: Money(reais: balance ?? 0), balanceAt: at,
                               closingDay: creditData?.balanceCloseDate.flatMap { Day(iso: $0)?.day },
                               dueDay: creditData?.balanceDueDate.flatMap { Day(iso: $0)?.day })
        }
    }

    public struct Tx: Decodable, Sendable {
        public struct Party: Decodable, Sendable { public let name: String? }
        public struct Payment: Decodable, Sendable { public let payer: Party?; public let receiver: Party? }
        public struct Merchant: Decodable, Sendable { public let name: String?; public let businessName: String? }
        public struct CreditCard: Decodable, Sendable { public let installmentNumber: Int?; public let totalInstallments: Int? }
        public let id: String
        public let description: String?
        public let descriptionRaw: String?
        public let amount: Double
        public let amountInAccountCurrency: Double?
        public let date: String
        public let type: String?
        public let status: String?
        public let paymentData: Payment?
        public let merchant: Merchant?
        public let creditCardMetadata: CreditCard?

        public func entry(accountId: String, cardId: String?) -> BankEntry? {
            // Compra pendente muda de id e de valor quando fecha. Espera fechar.
            guard status != "PENDING", let day = Pluggy.day(date) else { return nil }
            let value = Money(reais: abs(amountInAccountCurrency ?? amount))
            guard value.cents > 0 else { return nil }
            let out = type.map { $0 == "DEBIT" } ?? (amount < 0)
            var parts = [descriptionRaw ?? description ?? ""]
            for extra in [out ? paymentData?.receiver?.name : paymentData?.payer?.name, merchant?.name ?? merchant?.businessName] {
                if let extra, !Norm.key(parts.joined(separator: " ")).contains(Norm.key(extra)) { parts.append(extra) }
            }
            return BankEntry(providerId: id, accountId: accountId, cardId: cardId, day: day, amount: out ? -value : value,
                             raw: parts.filter { !$0.isEmpty }.joined(separator: " "), source: .banco,
                             installment: creditCardMetadata?.installmentNumber, installments: creditCardMetadata?.totalInstallments)
        }
    }

    static func instant(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// Meia-noite UTC é só a data. Qualquer outra hora é um instante, lido em São Paulo.
    static func day(_ s: String) -> Day? {
        if s.count <= 10 || s.contains("T00:00:00") { return Day(iso: s) }
        return instant(s).map { Day(date: $0) } ?? Day(iso: s)
    }
}
