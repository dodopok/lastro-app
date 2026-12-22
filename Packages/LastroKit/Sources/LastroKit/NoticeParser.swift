import Foundation

/// Lê o texto de um aviso do banco.
public struct Notice: Equatable, Sendable {
    public enum Kind: Sendable { case compra, pixEnviado, pixRecebido, estorno, pagamento }
    public var kind: Kind
    /// Sempre positivo; o sinal vem do tipo.
    public var amount: Money
    public var party: String
    public var cardHint: String?

    public var signed: Money { kind == .pixRecebido || kind == .estorno ? amount : -amount }
}

public enum NoticeParser {
    private static let refuse = ["CODIGO", "TOKEN", "SENHA", "RECUSAD", "NEGAD", "NAO AUTORIZAD", "NAO FOI", "CANCELAD", "AGENDAD",
                                 "VENCE", "FECHOU", "FATURA FECHADA", "LIMITE DE", "OFERTA", "EMPRESTIMO", "CASHBACK", "GANHE",
                                 "PARCELE", "DISPONIVEL PARA", "PRE-APROVAD", "SIMULE", "CONTRATE", "INVISTA", "COBRANCA PIX"]

    public static func parse(_ text: String) -> Notice? {
        let k = Norm.key(text)
        guard !refuse.contains(where: { k.contains($0) }) else { return nil }
        guard let (amount, _) = amount(in: text), amount.cents > 0 else { return nil }

        let kind: Notice.Kind
        if has(k, ["ESTORN", "DEVOLV", "REEMBOLS"]) {
            kind = .estorno
        } else if has(k, ["RECEBEU", "PIX RECEBIDO", "RECEBIDO", "CAIU NA SUA CONTA", "DEPOSITO", "TED RECEBIDA"]) {
            kind = .pixRecebido
        } else if has(k, ["COMPRA", "CARTAO", "DEBITO"]) {
            kind = .compra
        } else if has(k, ["PIX", "TRANSFER"]) {
            kind = .pixEnviado
        } else if has(k, ["PAGAMENTO", "PAGOU", "PAGO", "BOLETO"]) {
            kind = .pagamento
        } else {
            return nil
        }
        return Notice(kind: kind, amount: amount, party: party(in: text, kind: kind), cardHint: last4(in: k))
    }

    private static func has(_ k: String, _ words: [String]) -> Bool { words.contains { k.contains($0) } }

    /// O primeiro valor em reais do texto.
    static func amount(in text: String) -> (Money, Range<String.Index>)? {
        let pattern = #"R\$\s*((?:\d{1,3}(?:\.\d{3})+|\d+)(?:,\d{2})?)"#
        guard let r = text.range(of: pattern, options: .regularExpression) else { return nil }
        let digits = text[r].drop { !$0.isNumber }
        guard let m = BRL.parse(String(digits)) else { return nil }
        return (m, r)
    }

    /// O texto antes do título costuma ser "Compra aprovada"; o nome vem depois de "em", "para" ou "de".
    static func party(in text: String, kind: Notice.Kind) -> String {
        let flat = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // "Ana Souza enviou R$ 80,00 para você": o nome vem antes do verbo.
        if kind == .pixRecebido, let r = flat.range(of: #"(?i)[^:.!]+(?=\s+(?:te\s+)?(?:enviou|mandou|transferiu)\b)"#, options: .regularExpression) {
            let name = flat[r].trimmingCharacters(in: .whitespaces)
            if name.count >= 2 { return name }
        }
        let connectors = kind == .pixRecebido ? ["de", "por"] : ["em", "no estabelecimento", "na loja", "para", "pra", "a", "de"]
        for c in connectors {
            // O nome termina em data, hora, cartão, ponto final ou fim do texto.
            let pattern = "(?i)(?<=\\s)\(c)\\s+(?!R\\$|\\d)(.+?)(?=\\s+(?:em \\d|no dia|dia \\d|às|as \\d|a partir|no valor|no cart|no d[eé]bito|no cr[eé]dito|com o cart|(?:para|no|do) (?:o |seu |teu )?cart|com cart|cart[aã]o|final \\d|foi|no app|de R\\$|R\\$|aprovad|realizad|via|por Pix)|[.!;,](?:\\s|$)|$)"
            guard let r = flat.range(of: pattern, options: .regularExpression) else { continue }
            let name = flat[r].dropFirst(c.count).trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!"))
            let key = Norm.key(name)
            if name.count >= 2, !["SUA CONTA", "SEU CARTAO", "SEU PIX", "VALOR", "COMPRA", "DEBITO", "CREDITO"].contains(where: { key.hasPrefix($0) }) {
                return name
            }
        }
        // "Compra aprovada: R$ 72,57 IFOOD *LOJA": sobra o que vem depois do valor.
        if let (_, r) = amount(in: flat) {
            let rest = flat[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-·"))
            if rest.count >= 2, rest.count <= 40, rest.first?.isNumber == false { return rest }
        }
        return ""
    }

    static func last4(in key: String) -> String? {
        guard let r = key.range(of: #"FINAL\s*\d{4}"#, options: .regularExpression) else { return nil }
        return String(key[r].suffix(4))
    }
}
