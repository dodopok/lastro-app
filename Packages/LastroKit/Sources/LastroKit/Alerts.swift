import Foundation

/// Algo com prazo. Some quando a pessoa resolve.
public struct Alert: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case late, short, due, pace }
    public var kind: Kind
    public var id: String
    public var title: String
    public var body: String
    public var billId: String?
    /// O mês da conta, para marcar como paga no lugar certo.
    public var month: String?
    public var days: Int?
    public var category: Category?
}

/// "Luz, água e gás"
func listed(_ names: [String]) -> String {
    names.count > 1 ? names.dropLast().joined(separator: ", ") + " e " + names.last! : names.first ?? ""
}

extension Category {
    /// Mercado e farmácia são necessidade; o corte sai do resto.
    static let needed: [Category] = [.mercado, .farmacia]
}

extension Engine {
    /// Do mais urgente para o menos.
    public var alerts: [Alert] {
        struct One { var b: Bill, day: Day, days: Int, amount: Money, month: String }
        var late: [One] = [], due: [One] = [], out: [Alert] = []
        let c = current, before = currentIndex > 0 ? cycles[currentIndex - 1] : nil
        for b in data.bills {
            // Do mês passado só cobra parcela que já estava anotada, para não inventar atraso.
            let old = before.flatMap { p in b.itemsFrom.map { $0 <= p.key } == true ? p : nil }
            for x in [old, c].compactMap({ $0 }) {
                let value = amount(of: b, in: x)
                guard let day = dueDate(of: b, in: x), value.cents > 0, state(of: b, in: x) == .open else { continue }
                let one = One(b: b, day: day, days: today.days(until: day), amount: value, month: x.key)
                if one.days < 0 { late.append(one) } else if day < next.start { due.append(one) }
            }
        }
        for x in late {
            out.append(Alert(kind: .late, id: "late-\(x.b.id)-\(x.month)", title: "\(x.b.name): venceu em \(x.day.long)",
                             body: "São \(BRL.format(x.amount)) no plano, e o atraso pode ter juros. Se já pagou, marque aqui.", billId: x.b.id, month: x.month, days: x.days))
        }
        let all = late + due, total = all.sum(\.amount), has = max(.zero, balance) + coming(in: c)
        if !data.accounts.isEmpty, total > has {
            out.append(Alert(kind: .short, id: "short-\(c.key)", title: "Faltam \(BRL.rounded(total - has)) pro que vence antes do salário",
                             body: "\(listed(all.map(\.b.name))): \(BRL.format(total)). Você tem \(BRL.format(has)) até \(next.start.long)."))
        }
        for x in due.enumerated().filter({ $0.element.days <= 3 }).sorted(by: { ($0.element.days, $0.offset) < ($1.element.days, $1.offset) }).map(\.element) {
            let when = x.days == 0 ? "hoje" : x.days == 1 ? "amanhã" : "em \(x.days) dias"
            out.append(Alert(kind: .due, id: "due-\(x.b.id)-\(x.month)", title: "\(x.b.name) vence \(when)",
                             body: "São \(BRL.format(x.amount)), em \(x.day.long).\(x.b.pix == nil ? "" : " O Pix pra pagar já está salvo.")", billId: x.b.id, month: x.month, days: x.days))
        }
        let passed = c.start.days(until: today) + 1
        for l in lines(in: c) where l.isLimit && passed >= 5 && l.spent < l.reference && l.spent.cents * 2 >= l.reference.cents {
            let ends = c.start.adding(days: passed * l.reference.cents / l.spent.cents)
            guard ends.days(until: next.start) >= 3 else { continue }
            out.append(Alert(kind: .pace, id: "pace-\(l.category.rawValue)-\(c.key)", title: "\(l.category.name) acaba antes do salário",
                             body: "Já foram \(BRL.rounded(l.spent)) de \(BRL.rounded(l.reference)). Nesse ritmo, o limite termina em \(ends.long). Com \(BRL.rounded((-l.over).divided(by: daysToNext))) por dia, dá até \(next.start.long).",
                             category: l.category))
        }
        return out
    }
}
