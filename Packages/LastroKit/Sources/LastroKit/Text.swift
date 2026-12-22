import Foundation

public enum Norm {
    /// Maiúsculas, sem acento e com espaços simples, para comparar textos do banco.
    public static func key(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .uppercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Algum dos trechos aparece no texto? Trecho vazio nunca casa.
    public static func matches(_ text: String, _ patterns: [String]) -> Bool {
        guard !patterns.isEmpty else { return false }
        let t = key(text)
        return patterns.contains { p in
            let k = key(p)
            return !k.isEmpty && t.contains(k)
        }
    }

    static let small: Set<String> = ["DE", "DA", "DO", "DAS", "DOS", "E"]
    static let company: Set<String> = ["LTDA", "LTDA.", "LT", "SA", "S.A.", "S.A", "S/A", "ME", "EIRELI", "EPP", "COMERCIO",
                                       "COMERCIAL", "COME", "COMERC", "CIA"]

    /// "PADARIA DO ZE LTDA" vira "Padaria do Ze".
    public static func title(_ s: String) -> String {
        var words = s.split(whereSeparator: \.isWhitespace).map(String.init)
        while let last = words.last, words.count > 1,
              company.contains(last.uppercased()) || small.contains(last.uppercased()) || last.count == 1 { words.removeLast() }
        return words.enumerated().map { i, w in
            if i > 0, small.contains(w.uppercased()) { return w.lowercased() }
            return w.prefix(1).uppercased() + w.dropFirst().lowercased()
        }.joined(separator: " ")
    }
}
