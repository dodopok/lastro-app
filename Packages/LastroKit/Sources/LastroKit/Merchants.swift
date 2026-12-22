import Foundation

/// Reconhece lojas brasileiras comuns pelo texto do banco.
public enum Merchants {
    public struct Hit: Equatable, Sendable {
        public var title: String
        public var category: Category?
    }

    private static let known: [(String, String?, Category)] = [
        ("UBER *ONE", "Uber One", .servicos), ("UBER", "Uber", .transporte), ("99 TECNOLOGIA", "99", .transporte),
        ("99APP", "99", .transporte), ("99*", "99", .transporte), ("POSTO", nil, .transporte), ("ALLPARK", "Allpark", .transporte),
        ("PAREBEM", "Parebem", .transporte), ("ESTAPAR", "Estapar", .transporte), ("ESTACIONAMENTO", nil, .transporte),
        ("ZUL ", "Zona Azul", .transporte), ("SEM PARAR", "Sem Parar", .transporte), ("^METRO", nil, .transporte),
        ("DROGASIL", "Drogasil", .farmacia), ("DROGARIA", nil, .farmacia), ("DROGA RAIA", "Droga Raia", .farmacia),
        ("^RAIA", "Droga Raia", .farmacia), ("RD SAUDE", "Droga Raia", .farmacia), ("PAGUE MENOS", "Pague Menos", .farmacia),
        ("IMIFARMA", "Extrafarma", .farmacia), ("FARMACIA", nil, .farmacia),
        ("SUPERMERC", nil, .mercado), ("MERCADO PAGO", "Mercado Pago", .compras), ("MERCADOLIVRE", "Mercado Livre", .compras),
        ("MERCADO LIVRE", "Mercado Livre", .compras), ("CARREFOUR", "Carrefour", .mercado), ("PAO DE ACUCAR", "Pão de Açúcar", .mercado),
        ("SENDAS", "Assaí", .mercado), ("ASSAI", "Assaí", .mercado), ("ATACADAO", "Atacadão", .mercado), ("ROLDAO", "Roldão", .mercado),
        ("HIROTA", "Hirota", .mercado), ("SHOPPER", "Shopper", .mercado), ("EMPORIO", nil, .mercado), ("HORTIFRUTI", nil, .mercado),
        ("SACOLAO", nil, .mercado), ("CARNES", nil, .mercado), ("COMPANHIA BRASILEI", "Pão de Açúcar", .mercado),
        ("CINEMARK", "Cinemark", .lazer), ("INGRESSO", "Ingresso.com", .lazer), ("UHUU", "Uhuu", .lazer), ("SYMPLA", "Sympla", .lazer),
        ("TEATRO", nil, .lazer), ("CINEMA", nil, .lazer), ("STEAM", "Steam", .lazer),
        ("NETFLIX", "Netflix", .servicos), ("SPOTIFY", "Spotify", .servicos), ("APPLE.COM", "Apple", .servicos),
        ("GOOGLE", "Google", .servicos), ("OPENAI", "OpenAI", .servicos), ("ANTHROPIC", "Anthropic", .servicos),
        ("CLAUDE", "Claude", .servicos), ("NIC. BR", "Registro.br", .servicos), ("NIC.BR", "Registro.br", .servicos),
        ("EBANX", "Ebanx", .servicos), ("DLOCAL", "dLocal", .servicos), ("VINDI", "Vindi", .servicos),
        ("PICPAY", "PicPay", .servicos), ("DISNEY", "Disney+", .servicos), ("PRIME VIDEO", "Prime Video", .servicos),
        ("TIKTOK", "TikTok Shop", .compras), ("AMAZON", "Amazon", .compras), ("SHOPEE", "Shopee", .compras), ("SHEIN", "Shein", .compras),
        ("PIX MARKETPLACE", "Pix Marketplace", .compras), ("MAGALU", "Magalu", .compras), ("AMERICANAS", "Americanas", .compras),
        ("KALUNGA", "Kalunga", .compras), ("CORREIOS", "Correios", .compras), ("LIVRARIA", nil, .compras), ("LOJAS", nil, .compras),
        ("PRESENTES", nil, .compras), ("BARBEARIA", nil, .compras), ("BARBERSHOP", nil, .compras), ("RENNER", "Renner", .compras),
        ("KOIN", "Koin", .parcelas), ("MAREE", "Maree", .parcelas), ("AIBR", "AIBR", .parcelas), ("BRADESCARD", "Bradescard", .parcelas),
        ("SBUX", "Starbucks", .restaurantes), ("STARBUCKS", "Starbucks", .restaurantes), ("ARCOS DOURADOS", "McDonald's", .restaurantes),
        ("PADARIA", nil, .restaurantes), ("PANIFICADORA", nil, .restaurantes), ("RESTAURANTE", nil, .restaurantes),
        ("CAFE", nil, .restaurantes), ("BURG", nil, .restaurantes), ("PIZZA", nil, .restaurantes), ("LANCHONETE", nil, .restaurantes),
        ("RAPPI", "Rappi", .delivery), ("KEETA", "Keeta", .delivery), ("ZE DELIVERY", "Zé Delivery", .delivery),
        ("LINHAS AEREAS", nil, .transporte), ("ESTACIONA", nil, .transporte), ("TORRADORES", nil, .mercado), ("SUSHI", nil, .restaurantes),
        ("CHOPERIA", nil, .restaurantes), ("RENEGOCIACAO", nil, .dividas), ("SALDO DEV", "Saldo devedor", .dividas),
    ]

    private static let groceryOnDelivery = ["SUPERMERC", "MERCADO", "EMPORIO", "SHOPPER", "ROLDAO", "SENDAS", "ASSAI", "CARREFOUR",
                                            "HIROT", "COMPANHIA BRASILEI", "HORTI", "SACOLAO", "PAO DE AC", "REDE INTEGRADA", "HORTUS"]
    /// O que chega pelo iFood e não é comida.
    private static let goodsOnDelivery = ["AMERICANAS", "UTILIDADES", "PRECOLANDIA", "PAPELARIA"]
    private static let pharmacyOnDelivery = ["DROGAR", "DROGA", "FARMA", "RAIA"]

    public static func identify(_ raw: String) -> Hit {
        let k = Norm.key(raw)
        // iFood manda o nome da loja depois do asterisco.
        if let r = k.range(of: "IFD*") ?? k.range(of: "IFOOD *") {
            let store = String(k[r.upperBound...]).drop { $0.isNumber || $0 == "." || $0 == " " }
            let name = Norm.title(String(store))
            if pharmacyOnDelivery.contains(where: { store.contains($0) }) { return Hit(title: "iFood: \(name)", category: .farmacia) }
            if groceryOnDelivery.contains(where: { store.contains($0) }) { return Hit(title: "iFood: \(name)", category: .mercado) }
            if goodsOnDelivery.contains(where: { store.contains($0) }) { return Hit(title: "iFood: \(name)", category: .compras) }
            return Hit(title: name.isEmpty ? "iFood" : "iFood: \(name)", category: .delivery)
        }
        if k.contains("IFOOD") || k.hasPrefix("IFD") { return Hit(title: "iFood", category: .delivery) }
        for (needle, title, category) in known where needle.hasPrefix("^") ? k.hasPrefix(needle.dropFirst()) : k.contains(needle) {
            return Hit(title: title ?? Norm.title(clean(raw)), category: category)
        }
        return Hit(title: Norm.title(clean(raw)), category: nil)
    }

    /// Tira o que o banco cola em volta do nome.
    static func clean(_ raw: String) -> String {
        var s = raw
        let prefixes = ["PIX ENVIADO", "PIX RECEBIDO", "PIX TRANSF", "PIX QRS", "PIX QR CODE", "PAGAMENTO DE PIX QR CODE",
                        "COMPRA DÉBITO", "COMPRA DEBITO", "COMPRA CARTAO", "TED RECEBIDA", "RSCSS", "RSHOP", "INT ", "DEB AUTOR",
                        "PAGAMENTO DE BOLETO", "PAG BOLETO", "PAY "]
        for p in prefixes where s.uppercased().hasPrefix(p) { s = String(s.dropFirst(p.count)) }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " -·*:"))
        // Data no fim, como "PADARIA 21/12".
        if let r = s.range(of: #"\s*\d{2}/\d{2}(/\d{2,4})?$"#, options: .regularExpression) { s.removeSubrange(r) }
        if let star = s.firstIndex(of: "*"), s.distance(from: s.startIndex, to: star) <= 4 { s = String(s[s.index(after: star)...]) }
        return s.isEmpty ? raw : s
    }
}
