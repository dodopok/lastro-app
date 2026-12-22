import Foundation

// O que o app pede ao servidor, além da leitura. Quem entende e calcula é ele (`web/actions.js`).

/// Uma mudança que precisa das regras do servidor.
public enum Action: Encodable, Sendable {
    public enum IncomeChange: String, Encodable, Sendable { case always, once }

    public struct Answer: Encodable, Sendable {
        public var id: String
        public var category: Category?
        public var billId: String?
        public var label: PixLabel?
        public var incomeId: String?
        public var change: IncomeChange?
        public var remember: Bool

        public init(id: String, category: Category? = nil, billId: String? = nil, label: PixLabel? = nil, incomeId: String? = nil, change: IncomeChange? = nil, remember: Bool = false) {
            self.id = id
            self.category = category
            self.billId = billId
            self.label = label
            self.incomeId = incomeId
            self.change = change
            self.remember = remember
        }
    }

    case answer(Answer)
    case recategorize(id: String, category: Category, similar: Bool)
    case claim(incomeId: String)
    case items(billId: String, items: [Bill.Item], month: String)
    case receive(amount: Money, incomeId: String?, name: String, day: Day)
    case pay(billId: String, month: String, amount: Money, day: Day)
    case statement(text: String, cardId: String?)
    case replace(text: String, start: Bool)

    /// Quem muda os dados é o servidor, e o que a tela já mostra é só uma prévia. "Reconhecer" vem depois de salvar a entrada, então manda os dois.
    var isPreviewed: Bool { if case .claim = self { false } else { true } }

    private struct Recategorize: Encodable { var id: String; var category: Category; var similar: Bool }
    private struct Claim: Encodable { var id: String }
    private struct Items: Encodable { var billId: String; var items: [Bill.Item]; var month: String }
    private struct Receive: Encodable { var amount: Money; var incomeId: String?; var name: String; var day: Day }
    private struct Pay: Encodable { var billId: String; var month: String; var amount: Money; var day: Day }
    private struct Statement: Encodable { var text: String; var cardId: String? }
    private struct Replace: Encodable { var text: String; var start: Bool }

    private enum Keys: String, CodingKey { case action, args }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        func put(_ name: String, _ args: some Encodable) throws {
            try c.encode(name, forKey: .action)
            try c.encode(args, forKey: .args)
        }
        switch self {
        case .answer(let a): try put("responder", a)
        case .recategorize(let id, let category, let similar): try put("categoria", Recategorize(id: id, category: category, similar: similar))
        case .claim(let id): try put("reconhecer", Claim(id: id))
        case .items(let id, let items, let month): try put("compras", Items(billId: id, items: items, month: month))
        case .receive(let amount, let id, let name, let day): try put("recebi", Receive(amount: amount, incomeId: id, name: name, day: day))
        case .pay(let id, let month, let amount, let day): try put("pagar", Pay(billId: id, month: month, amount: amount, day: day))
        case .statement(let text, let card): try put("importar", Statement(text: text, cardId: card))
        case .replace(let text, let start): try put("trocar", Replace(text: text, start: start))
        }
    }
}

/// O que vai em `POST /api/app/mudar`: campos, uma ação, ou os dois.
public struct ChangeRequest: Encodable, Sendable {
    public var patch: Patch?
    public var action: Action?

    public init(patch: Patch? = nil, action: Action? = nil) {
        self.patch = patch
        self.action = action
    }

    private enum Keys: String, CodingKey { case patch }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        if let patch, !patch.isEmpty { try c.encode(patch, forKey: .patch) }
        try action?.encode(to: encoder)
    }
}

/// Além da leitura nova, os números que permitem desfazer só esta mudança.
public struct ChangeAnswer: Decodable, Sendable {
    public struct Result: Decodable, Sendable { public var added: Int? }
    public var before: Int
    public var rev: Int
    public var result: Result?
}

public struct PurchaseAnswer: Decodable, Equatable, Sendable {
    struct Month: Decodable, Equatable, Sendable { var cycle: String; var without: Money; var with: Money }
    var verdict: String
    var months: [Month]
    var installment: Money
}

/// O que já está anotado e pode ser este mesmo recebimento.
public struct NotedAnswer: Decodable, Equatable, Sendable {
    public struct Noted: Decodable, Equatable, Sendable {
        public var id: String
        /// Mesmo valor: anotar de novo seria em dobro.
        public var same: Bool
    }
    public var noted: Noted?
}

/// O texto para colar no banco com outro valor.
public struct CodeAnswer: Decodable, Equatable, Sendable { public var code: String? }

/// Que chave ou código é este. Onze números podem servir de CPF e de celular: vêm os dois.
public struct KeyAnswer: Decodable, Equatable, Sendable {
    public struct Option: Decodable, Equatable, Sendable, Identifiable {
        public var kind: String
        public var name: String
        /// Como guardar na conta.
        public var save: String
        /// O que esperar deste tipo.
        public var what: String
        public var id: String { kind }
    }
    public var options: [Option]
}

/// Como o servidor leu o texto de um aviso.
public struct NoticeAnswer: Decodable, Equatable, Sendable {
    public struct Notice: Decodable, Equatable, Sendable {
        public var amount: Money
        public var title: String
        public var category: Category
    }
    public var notice: Notice?
}

public struct ItemsAnswer: Decodable, Equatable, Sendable { public var items: [Bill.Item] }

/// O que há num arquivo, antes de trazer.
public struct FileAnswer: Decodable, Equatable, Sendable {
    public enum Kind: String, Decodable, Sendable { case lastro, extrato }
    public var kind: Kind
    public var transactions: Int
    public var bills: Int?
    public var incomes: Int?
}
