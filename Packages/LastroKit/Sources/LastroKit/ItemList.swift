import Foundation

extension Bill.Item {
    /// Lê uma lista colada, uma compra por linha: "Geladeira 3/10 249,90". A parcela escrita é a de `month`.
    public static func parse(_ text: String, month: String) -> [Bill.Item] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let line = String(line)
            guard let v = line.matches(of: /(?:R\$\s*)?(\d{1,3}(?:\.\d{3})+|\d+),(\d{2})(?!\d)/).last,
                  let whole = Int(v.1.replacing(".", with: "")), let cents = Int(v.2), whole * 100 + cents > 0 else { return nil }
            var rest = line.replacingCharacters(in: v.range, with: "")
            var number = 1, count: Int? = 1
            let part = rest.matches(of: /(\d{1,2})\s*(?:\/|[dD][eE])\s*(\d{1,2})/).last { m in
                guard let a = Int(m.1), let b = Int(m.2) else { return false }
                return a >= 1 && a <= b
            }
            if let part, let a = Int(part.1), let b = Int(part.2) {
                (number, count) = (a, b)
                rest.removeSubrange(part.range)
            } else if Norm.key(rest).contains(/TODO MES|MENSAL|ASSINATURA/) {
                count = nil
            }
            let title = rest.replacing(/(?:parcelas?|todo m[eê]s|mensal|R\$)/.ignoresCase(), with: " ")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " -–:;,.•*()"))
            return Bill.Item(title: title.isEmpty ? "Compra" : title, amount: Money(cents: whole * 100 + cents), count: count, first: MonthKey.shift(month, 1 - number))
        }
    }
}
