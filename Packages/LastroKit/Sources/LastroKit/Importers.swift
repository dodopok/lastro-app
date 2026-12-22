import Foundation

/// Um lançamento cru, de qualquer origem, antes de o app entender o que é.
public struct BankEntry: Hashable, Sendable {
    public var providerId: String?
    public var accountId: String?
    public var cardId: String?
    public var day: Day
    /// Negativo sai, positivo entra.
    public var amount: Money
    public var raw: String
    public var source: Source
    public var installment: Int?
    public var installments: Int?
    public var createdAt: Date

    public init(providerId: String? = nil, accountId: String? = nil, cardId: String? = nil, day: Day, amount: Money, raw: String,
                source: Source, installment: Int? = nil, installments: Int? = nil, createdAt: Date = Date()) {
        self.providerId = providerId
        self.accountId = accountId
        self.cardId = cardId
        self.day = day
        self.amount = amount
        self.raw = raw
        self.source = source
        self.installment = installment
        self.installments = installments
        self.createdAt = createdAt
    }
}

/// Extrato em OFX, que o Itaú e o Nubank exportam.
public enum OFX {
    public static func parse(_ text: String, cardId: String? = nil) -> [BankEntry] {
        text.components(separatedBy: "<STMTTRN>").dropFirst().compactMap { block in
            let body = block.components(separatedBy: "</STMTTRN>")[0]
            guard let date = tag("DTPOSTED", body), let day = day(date), let value = tag("TRNAMT", body),
                  let amount = decimal(value), amount.cents != 0 else { return nil }
            let memo = [tag("NAME", body), tag("MEMO", body)].compactMap { $0 }.joined(separator: " ")
            return BankEntry(providerId: tag("FITID", body).map { "ofx-\($0)-\(day.iso)-\(amount.cents)" }, cardId: cardId, day: day,
                             amount: amount, raw: memo.isEmpty ? "Lançamento" : memo, source: .arquivo)
        }
    }

    /// Saldo informado no arquivo.
    public static func balance(_ text: String) -> Money? {
        guard let r = text.range(of: "<LEDGERBAL>") else { return nil }
        return tag("BALAMT", String(text[r.upperBound...])).flatMap(decimal)
    }

    private static func tag(_ name: String, _ body: String) -> String? {
        guard let r = body.range(of: "<\(name)>") else { return nil }
        let v = body[r.upperBound...].prefix { $0 != "<" && !$0.isNewline }.trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }

    private static func day(_ s: String) -> Day? {
        guard s.count >= 8 else { return nil }
        let c = Array(s)
        return Day(iso: "\(String(c[0..<4]))-\(String(c[4..<6]))-\(String(c[6..<8]))")
    }

    /// OFX usa ponto decimal, mas há banco que manda vírgula.
    static func decimal(_ s: String) -> Money? {
        let t = s.contains(",") ? s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") : s
        return Double(t).map { Money(reais: $0) }
    }
}

/// CSV de extrato ou fatura com colunas de data, descrição e valor.
public enum CSVStatement {
    public static func parse(_ text: String, cardId: String? = nil) -> [BankEntry] {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard let head = lines.first else { return [] }
        let sep: Character = head.filter { $0 == ";" }.count >= head.filter { $0 == "," }.count && head.contains(";") ? ";" : ","
        let cols = split(head, sep).map(Norm.key)
        func find(_ names: [String]) -> Int? { cols.firstIndex { c in names.contains { c.contains($0) } } }
        guard let d = find(["DATA", "DATE"]), let v = find(["VALOR", "AMOUNT"]),
              let t = find(["DESCRI", "TITLE", "LANCAMENTO", "ESTABELECIMENTO", "HISTORICO"]) else { return [] }
        return lines.dropFirst().compactMap { line in
            let f = split(line, sep)
            guard f.count > max(d, v, t), let day = day(f[d]), let m = OFX.decimal(f[v].replacingOccurrences(of: "R$", with: "")
                .trimmingCharacters(in: .whitespaces)), m.cents != 0 else { return nil }
            // Fatura traz compra como valor positivo.
            return BankEntry(cardId: cardId, day: day, amount: cardId == nil ? m : -m, raw: f[t], source: .arquivo)
        }
    }

    static func day(_ s: String) -> Day? {
        if let d = Day(iso: s) { return d }
        let p = s.split(separator: "/").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Day(iso: "\(p[2] < 100 ? 2000 + p[2] : p[2])-\(Day.pad(p[1]))-\(Day.pad(p[0]))")
    }

    static func split(_ line: String, _ sep: Character) -> [String] {
        var out: [String] = [], cur = "", quoted = false
        for ch in line {
            if ch == "\"" { quoted.toggle() } else if ch == sep, !quoted { out.append(cur); cur = "" } else { cur.append(ch) }
        }
        out.append(cur)
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
