import Foundation

/// O que a tela Hoje mostra de cara. As contas são do servidor (`web/public/previsao.js`).
public struct Outlook: Decodable, Equatable, Sendable {
    public struct Point: Decodable, Equatable, Sendable {
        public var day: Day
        public var balance: Money
        public var note: String?
        /// "entrada" ou "conta", quando algo cai ou sai nesse dia.
        public var mark: String?
    }

    /// O que muda se a pessoa gastar esse valor hoje.
    public struct Test: Decodable, Equatable, Sendable {
        public var amount: Money
        public var perDay: Money
        public var end: Money
        public var text: String
        public var insight: String
    }

    public var days: [Point]
    /// A posição de hoje em `days`.
    public var now: Int
    public var end: Money
    public var next: Day
    public var nextName: String
    public var why: String
    public var insight: String
    public var whatIf: [Test]
}

/// Quanto já foi do combinado, contra o que seria normal nesta altura do mês.
public struct Rhythm: Decodable, Equatable, Sendable {
    public struct Line: Decodable, Equatable, Sendable, Identifiable {
        public var category: Category
        public var name: String
        public var spent: Money
        public var limit: Money
        public var over: Bool
        public var id: String { name }
    }

    public var name: String
    /// De 0 a 1, quanto do mês já passou.
    public var elapsed: Double
    public var tone: String
    public var text: String
    public var strong: String
    public var lines: [Line]
}

public struct WeekDay: Decodable, Equatable, Sendable, Identifiable {
    public struct Item: Decodable, Equatable, Sendable, Identifiable {
        /// "conta", "entrada" ou "assinatura".
        public var kind: String
        var id_: String
        public var name: String
        /// Vazio quando a cobrança é em dólar e ainda não há cotação.
        public var amount: Money?
        public var icon: String?
        public var letter: String?
        public var color: String?
        public var ink: String?
        public var id: String { "\(kind):\(id_)" }

        enum CodingKeys: String, CodingKey { case kind, id_ = "id", name, amount, icon, letter, color, ink }
    }

    public var day: Day
    public var label: String
    public var number: Int
    public var items: [Item]
    public var id: String { day.iso }
}

/// O calendário de assinaturas (`web/public/assinaturas.js`).
public struct Subscriptions: Decodable, Equatable, Sendable {
    public struct Fact: Decodable, Equatable, Sendable, Identifiable {
        public var name: String
        public var value: String
        public var id: String { name }
    }

    public struct Service: Decodable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var letter: String
        public var color: String
        public var ink: String
        /// "ativa", "recusada", "parada" ou "fora".
        public var state: String
        public var amount: Money?
        public var about: Bool
        /// O valor em dólar, como veio no recibo.
        public var original: String?
        public var next: Day?
        /// Só nas anotadas à mão.
        public var hand: String?
        public var note: String?
        public var facts: [Fact]

        /// "R$ 44,90", "≈ R$ 87,30" ou o valor em dólar.
        public func price(_ m: Money?) -> String { m.map { (about ? "≈ " : "") + BRL.format($0) } ?? original ?? "" }
    }

    public struct Charge: Decodable, Equatable, Sendable, Identifiable {
        public var day: Day
        public var sub: String
        public var amount: Money?
        /// "cobrada", "prevista" ou "recusada".
        public var state: String
        public var id: String { "\(day.iso) \(sub)" }
    }

    public struct Month: Decodable, Equatable, Sendable, Identifiable {
        public var key: String
        public var name: String
        public var title: String
        public var days: Int
        /// Em que coluna cai o dia 1º. Domingo é 0.
        public var first: Int
        public var total: Money
        public var label: String
        public var items: [Charge]
        public var id: String { key }

        /// As cobranças de cada dia que tem alguma.
        public var byDay: [Int: [Charge]] { Dictionary(grouping: items) { $0.day.day } }
    }

    public struct Failure: Decodable, Equatable, Sendable, Identifiable {
        public var sub: String
        public var off: Bool
        public var text: String
        public var id: String { sub }
    }

    public struct Ending: Decodable, Equatable, Sendable, Identifiable {
        public var last4: String
        public var text: String
        public var id: String { last4 }
    }

    public var list: [Service]
    public var months: [Month]
    /// A posição do mês atual em `months`.
    public var now: Int
    public var left: Money
    public var leftName: String
    public var perMonth: Money
    public var perYear: Money
    /// Quantas estão em dólar, sem cotação ainda.
    public var unknown: Int
    public var nextText: String?
    public var limitText: String?
    /// As que ainda saem neste mês, em ordem.
    public var next: [String]
    public var failed: [Failure]
    public var yearly: [String]
    public var cards: [Ending]

    public subscript(_ id: String) -> Service? { list.first { $0.id == id } }
}

extension Engine {
    public var outlook: Outlook? { reading.outlook.flatMap { $0.days.indices.contains($0.now) ? $0 : nil } }
    public var rhythm: Rhythm? { reading.rhythm }
    public var week: [WeekDay] { reading.week ?? [] }
    public var subscriptions: Subscriptions? { reading.subs.flatMap { $0.months.indices.contains($0.now) ? $0 : nil } }
}

extension Day {
    /// "Hoje, dia 12", "Amanhã, dia 13" ou "Quinta, dia 14".
    public func near(_ today: Day) -> String {
        let n = today.days(until: self)
        return "\(n == 0 ? "Hoje" : n == 1 ? "Amanhã" : weekdayName), dia \(day)"
    }
}

/// Um pedido de mudança na lista de assinaturas.
public struct BookChange: Encodable, Equatable, Sendable {
    var acao: String
    var id: String?
    var nome: String?
    var valor: Int?
    var dia: Int?

    public static func add(_ name: String, _ amount: Money, day: Int) -> BookChange { BookChange(acao: "anotar", nome: name, valor: amount.cents, dia: day) }
    public static func delete(_ id: String) -> BookChange { BookChange(acao: "apagar", id: id) }
    public static func stop(_ id: String) -> BookChange { BookChange(acao: "parar", id: id) }
    public static func resume(_ id: String) -> BookChange { BookChange(acao: "voltar", id: id) }
}
