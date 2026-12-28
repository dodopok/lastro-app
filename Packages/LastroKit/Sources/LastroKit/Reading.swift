import Foundation

/// As contas que o servidor fez (`web/view.js`). O app só lê: nenhum número daqui é calculado no iPhone.
/// Um app antigo precisa abrir respostas novas, então campo desconhecido é ignorado e tipo desconhecido vira algo neutro.
public struct Reading: Decodable, Equatable, Sendable {
    struct Span: Decodable, Equatable, Sendable {
        var key: String
        var start: Day
        var end: Day
        var year: Int
        var month: Int
        var received: Bool
    }

    struct BillMonth: Decodable, Equatable, Sendable {
        var state: String
        var paid: Money?
        var day: Day?
        var amount: Money
        var payer: String?
        var listed: Bool
    }

    struct IncomeMonth: Decodable, Equatable, Sendable {
        var amount: Money
        var payday: Day
        var received: Money
    }

    struct Month: Decodable, Equatable, Sendable {
        var income: Money
        var received: Money
        var flexSpent: Money
        var forecast: Engine.Forecast
        var spent: [String: Money]
        /// Pix para o par, por rótulo: "mesada", "casa" ou "fatura:<cartão>".
        var sent: [String: Money]
        var pix: [String]
        var lines: [Engine.CategoryLine]
        var balances: [Money]
        var bills: [String: BillMonth]
        var incomes: [String: IncomeMonth]
    }

    struct Carried: Decodable, Equatable, Sendable { var cycle: String; var bills: [String] }
    struct Paid: Decodable, Equatable, Sendable { var amount: Money; var cycle: String }
    struct Raised: Decodable, Equatable, Sendable { var billId: String; var amount: Money; var cycle: String }
    struct Due: Decodable, Equatable, Sendable { var cycle: String; var amount: Money; var gap: Int }
    struct Sender: Decodable, Equatable, Sendable { var pattern: String; var list: [String]; var total: Money }
    struct Invoice: Decodable, Equatable, Sendable { var closes: Day; var due: Day; var purchases: [String]; var total: Money; var committed: [Money] }

    struct Tab: Decodable, Equatable, Sendable {
        struct Line: Decodable, Equatable, Sendable { var id: String; var done: Int; var left: Money; var end: String? }
        var items: [Line]
        var sent: [String]
        var total: Money
        var left: Money
        var end: String?
        var from: String
        var months: [Engine.Tab.Month]
        var difference: Money
    }

    struct Tip: Decodable, Equatable, Sendable {
        struct Dry: Decodable, Equatable, Sendable { var cycle: String; var days: Int }
        var kind: String
        var title: String
        var body: String
        var category: String?
        var incomeId: String?
        var billId: String?
        var amount: Money?
        var reserve: Money?
        var limits: [String: Money]?
        /// O limite que o conselho sugere.
        var limit: Money?
        var partner: Bool?
        var dry: [Dry]?
    }

    /// O que há para pagar, com o texto pronto para colar no banco.
    struct Pay: Decodable, Equatable, Sendable {
        struct Item: Decodable, Equatable, Sendable {
            var bill: String
            var month: String
            var amount: Money
            var note: String
            var ready: Bool
            var waits: Bool
            var kind: String?
            var code: String?
            var withAmount: Bool
        }
        struct Group: Decodable, Equatable, Sendable { var income: String; var day: Day; var list: [Item] }
        struct Done: Decodable, Equatable, Sendable { var bill: String; var amount: Money; var transaction: String?; var note: String }
        var now: [Item]
        var waiting: [Item]
        var soon: [Item]
        var later: [Group]
        var paid: [Done]
        /// Faturas que chegaram e ainda não têm conta.
        var loose: Int
    }

    /// Um lembrete para o iPhone agendar. Vale a primeira hora que ainda não passou.
    public struct Reminder: Decodable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var body: String
        public var at: [Date]
    }

    /// Algo que acabou de mudar. Cada chave avisa uma vez.
    public struct News: Decodable, Equatable, Sendable {
        public var key: String
        public var title: String
        public var body: String
    }

    var today: Day
    var now: Int
    var cycles: [Span]
    var withData: [String]
    var daysToNext: Int
    var months: [String: Month]
    var safe: Engine.Safe
    var balance: Money
    var limitsTotal: Money
    var limitsActive: Bool
    var flexAverage: Money
    var averages: [String: Money]
    /// Limites sugeridos, pela porcentagem da média: "100", "80" e "60".
    var suggested: [String: [String: Money]]
    var questions: [String]
    var understood: Int
    var nextMonthsText: String
    var carried: Carried?
    var pending: [String: String]
    var lastPaid: [String: Paid]
    var raised: [Raised]
    var tabs: [String: Tab]
    var due: [String: Due]
    var drift: [String: Money]
    var unclaimed: [Sender]
    var invoices: [String: Invoice]
    var unlinked: [String]
    var alerts: [Alert]
    var advice: [Tip]
    var paydays: [String: [String: Day]]
    /// Falta na leitura que uma versão anterior guardou.
    var pay: Pay?
    /// A curva do saldo, o ritmo, a semana e as assinaturas. Faltam na leitura que uma versão anterior guardou.
    var outlook: Outlook?
    var rhythm: Rhythm?
    var week: [WeekDay]?
    var subs: Subscriptions?
    public var reminders: [Reminder]
    public var news: [News]

    /// Antes da primeira leitura: dois meses do calendário e nenhum valor.
    static func blank(_ today: Day) -> Reading {
        let first = Day(today.year, today.month, 1), second = first.adding(months: 1), third = first.adding(months: 2)
        func span(_ a: Day, _ b: Day) -> Span { Span(key: MonthKey.make(a.year * 12 + a.month - 1), start: a, end: b.adding(days: -1), year: a.year, month: a.month, received: false) }
        return Reading(today: today, now: 0, cycles: [span(first, second), span(second, third)], withData: [], daysToNext: max(1, today.days(until: second)), months: [:],
                       safe: .init(perDay: .zero, reason: .empty, openBills: .zero), balance: .zero, limitsTotal: .zero, limitsActive: false, flexAverage: .zero, averages: [:],
                       suggested: [:], questions: [], understood: 0, nextMonthsText: "", carried: nil, pending: [:], lastPaid: [:], raised: [], tabs: [:], due: [:], drift: [:],
                       unclaimed: [], invoices: [:], unlinked: [], alerts: [], advice: [], paydays: [:], pay: nil, reminders: [], news: [])
    }
}

/// Uma resposta do servidor: os dados, as contas e a marca que diz qual versão é esta.
public struct Snapshot: Decodable, Sendable {
    public struct Banks: Decodable, Equatable, Sendable {
        public var on: Bool
        public var error: String?
    }

    public var mark: String
    public var rev: Int
    public var data: AppData
    public var view: Reading
    public var banks: Banks

    public static func decode(_ raw: Data) throws -> Snapshot { try JSON.decoder.decode(Snapshot.self, from: raw) }
}

public enum JSON {
    public static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
    public static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }
}
