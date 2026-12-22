import Foundation

// MARK: - Categorias

public enum Category: String, Codable, CaseIterable, Sendable, Identifiable {
    // Dia a dia: têm limite.
    case delivery, mercado, restaurantes, transporte, compras, lazer, farmacia, servicos
    // Fixas e o resto.
    case casa, familia, dividas, parcelas, igreja, parceiro, saude, pessoas
    // Não são gasto.
    case renda, proprias, fatura

    public var id: String { rawValue }

    public static let flexible: [Category] = [.delivery, .mercado, .restaurantes, .transporte, .compras, .lazer, .farmacia, .servicos]
    /// As que aparecem na hora de escolher uma categoria à mão.
    public static let choices: [Category] = flexible + [.casa, .familia, .dividas, .parcelas, .igreja, .saude, .pessoas]

    public var isFlexible: Bool { Category.flexible.contains(self) }
    /// Dinheiro que só muda de lugar.
    public var isNeutral: Bool { self == .proprias || self == .fatura }

    public var name: String {
        switch self {
        case .delivery: "Delivery"
        case .mercado: "Mercado"
        case .restaurantes: "Restaurantes e cafés"
        case .transporte: "Transporte"
        case .compras: "Compras"
        case .lazer: "Lazer"
        case .farmacia: "Farmácia"
        case .servicos: "Assinaturas e serviços"
        case .casa: "Casa"
        case .familia: "Família"
        case .dividas: "Dívidas"
        case .parcelas: "Parcelas"
        case .igreja: "Igreja"
        case .parceiro: "Pix em casal"
        case .saude: "Saúde"
        case .pessoas: "Pix pra pessoas"
        case .renda: "Entradas"
        case .proprias: "Entre suas contas"
        case .fatura: "Pagamento de fatura"
        }
    }

    /// SF Symbol.
    public var symbol: String {
        switch self {
        case .delivery: "bicycle"
        case .mercado: "cart"
        case .restaurantes: "fork.knife"
        case .transporte: "car"
        case .compras: "bag"
        case .lazer: "ticket"
        case .farmacia: "pills"
        case .servicos: "globe"
        case .casa: "house"
        case .familia: "person.2"
        case .dividas: "doc.text"
        case .parcelas: "calendar"
        case .igreja: "building.columns"
        case .parceiro: "gift"
        case .saude: "heart.text.square"
        case .pessoas: "person"
        case .renda: "wallet.bifold"
        case .proprias: "arrow.left.arrow.right"
        case .fatura: "creditcard"
        }
    }
}

// MARK: - Lançamentos

public enum Source: String, Codable, Sendable {
    /// Veio do Meu Pluggy: é a verdade do banco.
    case banco
    /// Veio de um aviso no iPhone e espera a confirmação do banco.
    case aviso
    case manual
    /// Veio de um arquivo (extrato, fatura ou arquivo de início).
    case arquivo
}

public enum Spender: String, Codable, CaseIterable, Sendable { case casa, eu, parceiro }

/// Para que foi um Pix entre o casal.
public enum PixLabel: Hashable, Codable, Sendable {
    case mesada, casa
    case fatura(cardId: String)
}

/// A pergunta que o app faz quando não tem certeza.
public enum Question: Hashable, Codable, Sendable {
    case bill(billId: String)
    /// Quem paga o salário mandou outro valor.
    case incomeChange(incomeId: String)
    case partnerPix
    case incoming
    case split(count: Int)
    case outgoing
}

public struct Transaction: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var day: Day
    /// Negativo sai, positivo entra.
    public var amount: Money
    public var title: String
    public var raw: String
    public var category: Category
    public var source: Source
    public var accountId: String?
    public var cardId: String?
    public var providerId: String?
    public var billId: String?
    public var incomeId: String?
    public var spender: Spender?
    public var label: PixLabel?
    public var question: Question?
    /// Compra e estorno apontam um para o outro e somem das contas.
    public var refundPairId: String?
    public var installment: Int?
    public var installments: Int?
    /// A pessoa tirou das contas à mão.
    public var ignored: Bool
    /// A pessoa mexeu: importação nenhuma muda mais a categoria.
    public var edited: Bool
    public var createdAt: Date

    public init(id: String = UUID().uuidString, day: Day, amount: Money, title: String, raw: String = "",
                category: Category, source: Source, accountId: String? = nil, cardId: String? = nil,
                providerId: String? = nil, billId: String? = nil, incomeId: String? = nil, spender: Spender? = nil,
                label: PixLabel? = nil, question: Question? = nil, refundPairId: String? = nil,
                installment: Int? = nil, installments: Int? = nil, ignored: Bool = false, edited: Bool = false,
                createdAt: Date = Date()) {
        self.id = id
        self.day = day
        self.amount = amount
        self.title = title
        self.raw = raw.isEmpty ? title : raw
        self.category = category
        self.source = source
        self.accountId = accountId
        self.cardId = cardId
        self.providerId = providerId
        self.billId = billId
        self.incomeId = incomeId
        self.spender = spender
        self.label = label
        self.question = question
        self.refundPairId = refundPairId
        self.installment = installment
        self.installments = installments
        self.ignored = ignored
        self.edited = edited
        self.createdAt = createdAt
    }

    public var isOut: Bool { amount.cents < 0 }
    /// O texto do que foi anotado em "Recebi". Fica assim até o banco mostrar.
    static let byHand = "ANOTADO À MÃO"
    public var isByHand: Bool { source == .aviso && raw == Self.byHand }
    public var spent: Money { -amount }
    /// Entra nas somas de gasto e de renda.
    public var counts: Bool { !ignored && refundPairId == nil && !category.isNeutral }
}

// MARK: - Plano

/// Quando um salário costuma cair.
public enum PayRule: Hashable, Codable, Sendable {
    case businessDay(Int)
    case businessDayFromEnd(Int)
    case day(Int)

    public func date(year: Int, month: Int) -> Day {
        switch self {
        case .businessDay(let n): BankCalendar.businessDay(n, year: year, month: month)
        case .businessDayFromEnd(let n): BankCalendar.businessDayFromEnd(n, year: year, month: month)
        case .day(let d): Day(year, month, min(max(d, 1), Day.lastDay(year, month)))
        }
    }

    public var text: String {
        switch self {
        case .businessDay(let n): "\(n)º dia útil"
        case .businessDayFromEnd(1): "último dia útil"
        case .businessDayFromEnd(2): "penúltimo dia útil"
        case .businessDayFromEnd(let n): "\(n)º dia útil antes do fim"
        case .day(let d): "dia \(d)"
        }
    }
}

/// Contas com a chave de um mês, "2027-01".
public enum MonthKey {
    public static func index(_ k: String) -> Int {
        let p = k.split(separator: "-").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 12 + p[1] - 1 : 0
    }

    public static func make(_ index: Int) -> String { "\(index / 12)-\(Day.pad(index % 12 + 1))" }
    public static func shift(_ k: String, _ n: Int) -> String { make(index(k) + n) }
    public static func name(_ k: String) -> String { Day.months[index(k) % 12] }
    public static func year(_ k: String) -> Int { index(k) / 12 }
}

public struct Income: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var amount: Money
    public var rule: PayRule
    /// Trechos que identificam o depósito no extrato.
    public var matchers: [String]
    /// Faixa aceita em torno do valor, em %. Zero aceita qualquer valor.
    public var tolerance: Int
    public var enabled: Bool
    /// Valor extra só num mês, pela chave do mês (ex.: 13º).
    public var extras: [String: Extra]
    public var note: String?
    /// Valor novo a partir de um mês, pela chave do mês (ex.: aumento).
    public var changes: [String: Money]?
    /// Primeiro e último mês em que conta. Vazio é sempre.
    public var from: String?
    public var until: String?
    /// A entrada que esta substituiu (ex.: o emprego anterior).
    public var replaces: String?
    /// Não tem valor certo, então só conta depois que cai.
    public var variable: Bool?

    public var varies: Bool { variable == true }

    /// O valor num mês, contando os aumentos até lá.
    public func amount(at month: String) -> Money {
        changes?.filter { $0.key <= month }.max { $0.key < $1.key }?.value ?? amount
    }

    /// Emprego que ainda não começou ou já acabou não conta.
    public func isActive(_ month: String) -> Bool { (from ?? month) <= month && month <= (until ?? month) }

    public struct Extra: Hashable, Codable, Sendable {
        public var amount: Money
        public var reason: String
        public init(amount: Money, reason: String) { self.amount = amount; self.reason = reason }
    }

    public init(id: String = UUID().uuidString, name: String, amount: Money, rule: PayRule, matchers: [String] = [],
                tolerance: Int = 40, enabled: Bool = true, extras: [String: Extra] = [:], note: String? = nil) {
        self.id = id
        self.name = name
        self.amount = amount
        self.rule = rule
        self.matchers = matchers
        self.tolerance = tolerance
        self.enabled = enabled
        self.extras = extras
        self.note = note
    }
}

public struct Bill: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var category: Category
    public var amount: Money
    /// O salário que paga esta conta.
    public var incomeId: String?
    public var matchers: [String]
    /// Quando é fatura de um cartão.
    public var cardId: String?
    /// Quanto falta no total, para dívidas.
    public var debtLeft: Money?
    public var note: String?
    /// Chave ou código Pix para copiar na hora de pagar.
    public var pix: String?
    /// Meses (chave) em que foi marcada como paga ou pulada à mão.
    public var marks: [String: Mark]
    /// As compras que esta conta paga em parcelas. Com elas, o valor do mês é a soma do que vence.
    public var items: [Item]?
    /// Primeiro mês em que as compras estavam anotadas.
    public var itemsFrom: String?
    /// Dia do mês em que vence. Com ele, o app avisa antes.
    public var dueDay: Int?

    public struct Item: Identifiable, Hashable, Codable, Sendable {
        public var id: String
        public var title: String
        /// O valor de cada parcela.
        public var amount: Money
        /// Em quantas vezes. Vazio é todo mês.
        public var count: Int?
        /// O mês da primeira parcela.
        public var first: String
        public var note: String?

        public init(id: String = UUID().uuidString, title: String, amount: Money, count: Int? = 1, first: String, note: String? = nil) {
            self.id = id
            self.title = title
            self.amount = amount
            self.count = count
            self.first = first
            self.note = note
        }

        /// Qual parcela cai no mês, ou nil se nenhuma cai.
        public func number(in month: String) -> Int? {
            let n = MonthKey.index(month) - MonthKey.index(first) + 1
            return n >= 1 && n <= (count ?? n) ? n : nil
        }
    }

    public var hasItems: Bool { items?.isEmpty == false }
    public func itemsDue(in month: String) -> Money { (items ?? []).filter { $0.number(in: month) != nil }.sum(\.amount) }

    public enum Mark: String, Codable, Sendable { case paid, skipped }

    public init(id: String = UUID().uuidString, name: String, category: Category, amount: Money, incomeId: String? = nil,
                matchers: [String] = [], cardId: String? = nil, debtLeft: Money? = nil, note: String? = nil, pix: String? = nil,
                marks: [String: Mark] = [:]) {
        self.id = id
        self.name = name
        self.category = category
        self.amount = amount
        self.incomeId = incomeId
        self.matchers = matchers
        self.cardId = cardId
        self.debtLeft = debtLeft
        self.note = note
        self.pix = pix
        self.marks = marks
    }
}

public struct Card: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var closingDay: Int?
    public var dueDay: Int?
    /// Teto combinado por fatura.
    public var cap: Money?
    /// Trechos que identificam o pagamento da fatura.
    public var matchers: [String]
    /// Conta do Meu Pluggy ligada a este cartão.
    public var accountId: String?

    public init(id: String = UUID().uuidString, name: String, closingDay: Int? = nil, dueDay: Int? = nil,
                cap: Money? = nil, matchers: [String] = [], accountId: String? = nil) {
        self.id = id
        self.name = name
        self.closingDay = closingDay
        self.dueDay = dueDay
        self.cap = cap
        self.matchers = matchers
        self.accountId = accountId
    }
}

public struct Partner: Hashable, Codable, Sendable {
    public var name: String
    public var matchers: [String]
    /// A conta fixa que é a mesada.
    public var allowanceBillId: String?
    /// Tira da próxima mesada o que passou do combinado.
    public var discountOverflow: Bool

    public init(name: String, matchers: [String] = [], allowanceBillId: String? = nil, discountOverflow: Bool = false) {
        self.name = name
        self.matchers = matchers
        self.allowanceBillId = allowanceBillId
        self.discountOverflow = discountOverflow
    }
}

/// O que o app aprendeu com uma resposta.
public struct Rule: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var pattern: String
    /// Só vale perto deste valor, quando preenchido.
    public var near: Money?
    public var incoming: Bool
    public var category: Category
    public var billId: String?
    public var label: PixLabel?
    public var text: String

    public init(id: String = UUID().uuidString, pattern: String, near: Money? = nil, incoming: Bool = false,
                category: Category, billId: String? = nil, label: PixLabel? = nil, text: String) {
        self.id = id
        self.pattern = pattern
        self.near = near
        self.incoming = incoming
        self.category = category
        self.billId = billId
        self.label = label
        self.text = text
    }
}

/// As escolhas do passo a passo de um mês.
public struct MonthPlan: Hashable, Codable, Sendable {
    public var extras: [Extra]
    public var reserve: Money
    public var debts: Money
    public var done: Bool
    /// O dinheiro já saiu da conta, então não precisa mais ficar separado.
    public var reserveMoved: Bool
    public var debtsMoved: Bool

    public struct Extra: Identifiable, Hashable, Codable, Sendable {
        public var id: String
        public var name: String
        public var amount: Money
        public var note: String?
        /// Valor que o app sugere, em geral o do ano passado.
        public var suggested: Money?
        public var paid: Bool
        public init(id: String = UUID().uuidString, name: String, amount: Money, note: String? = nil,
                    suggested: Money? = nil, paid: Bool = false) {
            self.id = id
            self.name = name
            self.amount = amount
            self.note = note
            self.suggested = suggested
            self.paid = paid
        }
    }

    public init(extras: [Extra] = [], reserve: Money = .zero, debts: Money = .zero, done: Bool = false,
                reserveMoved: Bool = false, debtsMoved: Bool = false) {
        self.extras = extras
        self.reserve = reserve
        self.debts = debts
        self.done = done
        self.reserveMoved = reserveMoved
        self.debtsMoved = debtsMoved
    }

    public var extrasTotal: Money { extras.sum(\.amount) }
    /// O que ainda está na conta, mas já tem destino.
    public var held: Money {
        extras.filter { !$0.paid }.sum(\.amount) + (reserveMoved ? .zero : reserve) + (debtsMoved ? .zero : debts)
    }
}

// MARK: - Bancos

public struct BankAccount: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case conta, cartao }
    public var id: String
    public var itemId: String?
    public var name: String
    public var kind: Kind
    public var balance: Money
    public var balanceAt: Date
    public var closingDay: Int?
    public var dueDay: Int?

    public init(id: String, itemId: String? = nil, name: String, kind: Kind, balance: Money, balanceAt: Date,
                closingDay: Int? = nil, dueDay: Int? = nil) {
        self.id = id
        self.itemId = itemId
        self.name = name
        self.kind = kind
        self.balance = balance
        self.balanceAt = balanceAt
        self.closingDay = closingDay
        self.dueDay = dueDay
    }
}

public struct BankItem: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var status: String
    public var updatedAt: Date?
    public var consentExpiresAt: Date?

    public init(id: String, name: String, status: String, updatedAt: Date? = nil, consentExpiresAt: Date? = nil) {
        self.id = id
        self.name = name
        self.status = status
        self.updatedAt = updatedAt
        self.consentExpiresAt = consentExpiresAt
    }

    public var needsAttention: Bool { ["LOGIN_ERROR", "OUTDATED", "WAITING_USER_INPUT"].contains(status) }
}

/// Um aviso que chegou pelo Atalhos, com o que o app fez com ele.
public struct NoticeLog: Identifiable, Hashable, Codable, Sendable {
    public enum Outcome: String, Codable, Sendable { case anotado, repetido, ignorado }
    public var id: String
    public var at: Date
    public var text: String
    public var outcome: Outcome
    public var transactionId: String?

    public init(id: String = UUID().uuidString, at: Date, text: String, outcome: Outcome, transactionId: String? = nil) {
        self.id = id
        self.at = at
        self.text = text
        self.outcome = outcome
        self.transactionId = transactionId
    }
}

// MARK: - Tudo que o app guarda

public struct Settings: Hashable, Codable, Sendable {
    public var name: String
    /// Trechos do seu nome que identificam Pix entre contas suas.
    public var ownMatchers: [String]
    public var onboarded: Bool
    public var reminder: Bool
    public var limitAlert: Bool
    public var lock: Bool
    /// O salário que abre o mês.
    public var anchorIncomeId: String?
    /// Os limites só valem a partir deste dia.
    public var limitsFrom: Day?
    /// Última vez que o Meu Pluggy respondeu.
    public var lastSync: Date?

    public init(name: String = "", ownMatchers: [String] = [], onboarded: Bool = false, reminder: Bool = true,
                limitAlert: Bool = true, lock: Bool = false, anchorIncomeId: String? = nil, limitsFrom: Day? = nil) {
        self.name = name
        self.ownMatchers = ownMatchers
        self.onboarded = onboarded
        self.reminder = reminder
        self.limitAlert = limitAlert
        self.lock = lock
        self.anchorIncomeId = anchorIncomeId
        self.limitsFrom = limitsFrom
    }
}

public struct AppData: Hashable, Codable, Sendable {
    public static let currentVersion = 1
    public var version = AppData.currentVersion
    public var settings = Settings()
    public var incomes: [Income] = []
    public var bills: [Bill] = []
    public var cards: [Card] = []
    public var partner: Partner?
    /// Chave: `Category.rawValue`.
    public var limits: [String: Money] = [:]
    public var transactions: [Transaction] = []
    public var rules: [Rule] = []
    public var plans: [String: MonthPlan] = [:]
    public var accounts: [BankAccount] = []
    public var items: [BankItem] = []
    public var notices: [NoticeLog] = []
    /// O que a planilha previa sobrar, por mês.
    public var forecasts: [String: Money] = [:]

    public init() {}

    // Campo novo numa versão futura não pode impedir de abrir um arquivo antigo.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings) ?? Settings()
        incomes = try c.decodeIfPresent([Income].self, forKey: .incomes) ?? []
        bills = try c.decodeIfPresent([Bill].self, forKey: .bills) ?? []
        cards = try c.decodeIfPresent([Card].self, forKey: .cards) ?? []
        partner = try c.decodeIfPresent(Partner.self, forKey: .partner)
        limits = try c.decodeIfPresent([String: Money].self, forKey: .limits) ?? [:]
        transactions = try c.decodeIfPresent([Transaction].self, forKey: .transactions) ?? []
        rules = try c.decodeIfPresent([Rule].self, forKey: .rules) ?? []
        plans = try c.decodeIfPresent([String: MonthPlan].self, forKey: .plans) ?? [:]
        accounts = try c.decodeIfPresent([BankAccount].self, forKey: .accounts) ?? []
        items = try c.decodeIfPresent([BankItem].self, forKey: .items) ?? []
        notices = try c.decodeIfPresent([NoticeLog].self, forKey: .notices) ?? []
        forecasts = try c.decodeIfPresent([String: Money].self, forKey: .forecasts) ?? [:]
    }

    /// A entrada que vale naquele mês no lugar desta: quem saiu dá lugar a quem entrou.
    public func standIn(for id: String, in month: String) -> Income? {
        var i = incomes.first { $0.id == id }
        for _ in 0..<20 {
            guard let at = i, !at.isActive(month) else { return i }
            let before = at.from.map { month < $0 } ?? false
            i = before ? incomes.first { $0.id == at.replaces } : incomes.first { $0.replaces == at.id }
        }
        return nil
    }

    public func limit(_ c: Category) -> Money { limits[c.rawValue] ?? .zero }

    public static func decode(_ data: Data) throws -> AppData {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(AppData.self, from: data)
    }

    public func encoded(pretty: Bool = false) throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        return try e.encode(self)
    }
}
