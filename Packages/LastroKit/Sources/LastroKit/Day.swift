import Foundation

/// Um dia do calendário, sem hora nem fuso. No JSON é "2026-12-21".
public struct Day: Hashable, Comparable, Sendable, Codable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(_ year: Int, _ month: Int, _ day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init?(iso: String) {
        let p = iso.prefix(10).split(separator: "-")
        guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]),
              (1...12).contains(m), (1...Day.lastDay(y, m)).contains(d) else { return nil }
        self.init(y, m, d)
    }

    /// O dia em São Paulo naquele instante.
    public init(date: Date, timeZone: TimeZone = Day.saoPaulo) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        self.init(c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    public static let saoPaulo = TimeZone(identifier: "America/Sao_Paulo") ?? TimeZone(secondsFromGMT: -10_800)!

    public var iso: String { "\(year)-\(Day.pad(month))-\(Day.pad(day))" }

    // MARK: Conta de dias (algoritmo civil de Howard Hinnant)

    public var ordinal: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public init(ordinal: Int) {
        let z = ordinal + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let m = mp < 10 ? mp + 3 : mp - 9
        self.init(yoe + era * 400 + (m <= 2 ? 1 : 0), m, doy - (153 * mp + 2) / 5 + 1)
    }

    public func adding(days n: Int) -> Day { Day(ordinal: ordinal + n) }

    public func adding(months n: Int) -> Day {
        let total = year * 12 + month - 1 + n
        let y = total / 12, m = total % 12 + 1
        return Day(y, m, min(day, Day.lastDay(y, m)))
    }

    public func days(until other: Day) -> Int { other.ordinal - ordinal }

    /// 0 = domingo … 6 = sábado.
    public var weekday: Int { ((ordinal + 4) % 7 + 7) % 7 }

    public static func lastDay(_ y: Int, _ m: Int) -> Int {
        switch m {
        case 2: (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    /// Meio-dia em São Paulo, para agendar avisos sem surpresa de fuso.
    public func date(hour: Int = 12) -> Date {
        Date(timeIntervalSince1970: Double(ordinal * 86_400 + (hour + 3) * 3600))
    }

    // MARK: Texto

    static let months = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
                         "agosto", "setembro", "outubro", "novembro", "dezembro"]
    static let weekdays = ["Domingo", "Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado"]

    public var monthName: String { Day.months[month - 1] }
    public var weekdayName: String { Day.weekdays[weekday] }
    /// "21 de dezembro" · "1º de janeiro"
    public var long: String { "\(day == 1 ? "1º" : "\(day)") de \(monthName)" }
    /// "Segunda, 21 de dezembro"
    public var full: String { "\(weekdayName), \(long)" }
    /// "29/12"
    public var short: String { "\(day)/\(Day.pad(month))" }

    static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let d = Day(iso: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "dia inválido: \(s)"))
        }
        self = d
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(iso)
    }
}

/// Dias úteis bancários no Brasil.
public enum BankCalendar {
    public static func isBusinessDay(_ d: Day) -> Bool {
        d.weekday != 0 && d.weekday != 6 && !isHoliday(d)
    }

    /// Feriados nacionais, Carnaval e Corpus Christi, mais 31/12, quando o banco não abre.
    public static func isHoliday(_ d: Day) -> Bool {
        switch (d.month, d.day) {
        case (1, 1), (4, 21), (5, 1), (9, 7), (10, 12), (11, 2), (11, 15), (11, 20), (12, 25), (12, 31): return true
        default: return [-48, -47, -2, 60].contains(easter(d.year).days(until: d))
        }
    }

    public static func easter(_ y: Int) -> Day {
        let a = y % 19, b = y / 100, c = y % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let n = h + l - 7 * m + 114
        return Day(y, n / 31, n % 31 + 1)
    }

    /// O n-ésimo dia útil do mês (1 = primeiro).
    public static func businessDay(_ n: Int, year: Int, month: Int) -> Day {
        pick(n, from: (1...Day.lastDay(year, month)).map { Day(year, month, $0) })
    }

    /// O n-ésimo dia útil contando do fim (1 = último).
    public static func businessDayFromEnd(_ n: Int, year: Int, month: Int) -> Day {
        pick(n, from: (1...Day.lastDay(year, month)).reversed().map { Day(year, month, $0) })
    }

    private static func pick(_ n: Int, from days: [Day]) -> Day {
        let business = days.filter(isBusinessDay)
        return business[min(max(n, 1), business.count) - 1]
    }
}
