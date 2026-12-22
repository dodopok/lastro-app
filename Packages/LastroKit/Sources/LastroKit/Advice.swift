import Foundation

/// Uma sugestão com o número que a sustenta e um lugar para agir.
public struct Advice: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case dayToDay, topCategory(Category), oneOff(incomeId: String), dry([Dry]), installments, unlabeled, overLimit(Category)
        /// Um mês à frente que não fecha: quanto guardar do próximo e os limites que cabem.
        case gap(reserve: Money?, limits: [Category: Money]?)
        case billAmount(billId: String, amount: Money)
        case freed
        /// Dinheiro que sai sem estar em conta nem limite.
        case outside(partner: Bool)
    }
    public struct Dry: Equatable, Sendable {
        public var cycle: Cycle
        public var days: Int
    }
    public var kind: Kind
    public var title: String
    public var body: String
    /// Quanto muda por mês. Ordena a lista.
    public var impact: Money

    public var id: String { title }
}

extension Engine {
    /// Do maior para o menor efeito.
    public var advice: [Advice] {
        var out: [Advice] = []
        let next = self.next, after = cycle(2)

        // Os meses à frente que não fecham, e quanto a sobra do próximo cobre.
        let ahead = (1...4).map { (c: cycle($0), f: forecast(cycle($0))) }, bad = ahead.filter { $0.f.left.isNegative }
        if let (c, f) = bad.first, !data.incomes.isEmpty {
            let room = f.income - f.bills - f.extras, spare = max(.zero, ahead[0].f.left), need = bad.sum { -$0.f.left }
            let day = limitsTotal.cents > 0 ? "seus limites somam \(BRL.rounded(f.limits))" : "você costuma gastar \(BRL.rounded(f.limits))"
            let rest = room.cents > 0 ? "Sobram \(BRL.rounded(room)) pro dia a dia, e \(day)." : "As contas sozinhas já passam do que entra."
            let span = bad.count == 1 ? "essa diferença" : "os \(bad.count) meses que não fecham até \(ahead[3].c.name)"
            let more = spare >= need ? " Guardar \(BRL.rounded(need)) de \(next.name) cobre \(span)." : ""
            out.append(Advice(kind: .gap(reserve: spare >= need ? need : nil, limits: fitLimits(bad.min { $0.f.left < $1.f.left }!.c)),
                              title: "\(c.title) não fecha: faltam \(BRL.rounded(-f.left))",
                              body: "Entram \(BRL.rounded(f.income)) e as contas levam \(BRL.rounded(f.bills + f.extras)). \(rest)\(more)", impact: need))
        }

        // Quando o mês seguinte não fecha, o conselho de cima já diz quanto guardar.
        for i in data.incomes where i.enabled && bad.isEmpty {
            if let x = i.extras[next.key], x.amount.cents > 0 {
                let left = forecast(after).left
                let tail = left.isNegative ? " Em \(after.name), sem ele, faltam \(BRL.rounded(-left))." : ""
                out.append(Advice(kind: .oneOff(incomeId: i.id), title: "Guarde os \(BRL.rounded(x.amount)) a mais",
                                  body: "Eles vêm de \(x.reason) e só aparecem em \(next.name).\(tail)", impact: x.amount))
            }
        }

        let day = flexAverage
        if day.cents > 0, limitsTotal.cents == 0 || limitsTotal > day {
            let left = income(in: after) - forecast(after).bills - day
            let tail = left.isNegative ? "No ritmo de hoje, \(after.name) fecha em \(BRL.rounded(left))." : "Um limite por categoria mostra cedo quando o mês aperta."
            out.append(Advice(kind: .dayToDay, title: "O dia a dia custa \(BRL.rounded(day)) por mês",
                              body: "É a soma de delivery, mercado, transporte, compras e saídas. \(tail)", impact: day.divided(by: 5)))
        }

        for l in lines(in: current) where l.isLimit && l.over.cents > 0 && l.reference.cents > 0 {
            out.append(Advice(kind: .overLimit(l.category), title: "\(l.category.name) passou \(BRL.rounded(l.over)) do limite",
                              body: "Você separou \(BRL.rounded(l.reference)) e já gastou \(BRL.rounded(l.spent)). Dá pra compensar em outra categoria até \(next.start.long).",
                              impact: l.over))
        }

        for b in data.bills where !b.hasItems && b.id != data.partner?.allowanceBillId {
            let paid = averageBase.compactMap { c -> Money? in if case .paid(let v, .some) = state(of: b, in: c) { v } else { nil } }
            guard paid.count >= 2 else { continue }
            let usual = Money(cents: paid.sum { $0 }.divided(by: paid.count).divided(by: 100).cents * 100), off = usual - b.amount
            guard off.magnitude.cents >= 3000, off.magnitude.cents * 100 >= b.amount.cents * 15 else { continue }
            out.append(Advice(kind: .billAmount(billId: b.id, amount: usual), title: "\(b.name) costuma dar \(BRL.rounded(usual))",
                              body: "No plano está \(BRL.rounded(b.amount)). Nos últimos meses vieram \(listed(paid.map(BRL.rounded))).", impact: off.magnitude))
        }

        // Parcelas que acabam logo e o que elas liberam.
        for n in 0...2 {
            let c = cycle(n), done = data.bills.flatMap { $0.items ?? [] }.filter { x in x.count != nil && x.number(in: c.key) == x.count }, free = done.sum(\.amount)
            guard free.cents >= 10_000 else { continue }
            out.append(Advice(kind: .freed, title: "A partir de \(cycle(n + 1).name) sobram \(BRL.rounded(free)) a mais",
                              body: "\(done.count == 1 ? "Acaba" : "Acabam"): \(listed(done.map(\.title))). Já escolha o destino: guardar ou adiantar outra dívida.",
                              impact: free.divided(by: 3)))
            break
        }

        let cuttable = Category.flexible.filter { !Category.needed.contains($0) }
        if let top = cuttable.max(by: { average($0) < average($1) }), average(top).cents >= 30_000 {
            let cut = average(top).divided(by: 3)
            out.append(Advice(kind: .topCategory(top), title: "Tirar um terço de \(top.name.lowercased()) libera \(BRL.rounded(cut)) por mês",
                              body: "Você gasta \(BRL.rounded(average(top))) por mês, em média. Em um ano, o corte vira \(BRL.rounded(cut * 12)).", impact: cut))
        }

        let dry = withData.suffix(3).compactMap { c in daysUntilDry(in: c).map { Advice.Dry(cycle: c, days: $0) } }.filter { $0.days > 0 }
        if !dry.isEmpty, dry.contains(where: { $0.days < 25 }) {
            let avg = dry.map(\.days).reduce(0, +) / dry.count
            out.append(Advice(kind: .dry(dry), title: "O salário acaba antes do mês",
                              body: "A conta fica com menos de R$ 100 uns \(avg) dias depois do salário. Separar o valor das contas no dia do pagamento segura isso.",
                              impact: Money(cents: 50_000)))
        }

        let inst = average(.parcelas)
        if inst.cents >= 10_000 {
            out.append(Advice(kind: .installments, title: "Parcelas levam \(BRL.rounded(inst)) por mês",
                              body: "Segurar parcelas novas por três meses devolve esse espaço aos poucos.", impact: inst.divided(by: 3)))
        }

        let loose = outside
        if loose.total.cents >= 50_000 {
            var parts: [String] = []
            if loose.partner.cents >= 5000 { parts.append("\(BRL.rounded(loose.partner)) em Pix com \(data.partner?.name ?? "seu par")") }
            if loose.others.cents >= 5000 { parts.append("\(BRL.rounded(loose.others)) em Pix pra pessoas e outros") }
            out.append(Advice(kind: .outside(partner: loose.partner >= loose.others), title: "Uns \(BRL.rounded(loose.total)) por mês saem fora do plano",
                              body: "\(parts.count == 2 ? "São" : "É") \(listed(parts)), já descontado o que voltou. A previsão não conta isso, então o mês fica mais apertado do que parece.",
                              impact: loose.total))
        }

        if let p = data.partner, loose.partner.cents < 50_000 {
            let blank = partnerPix(in: current).filter { $0.isOut && $0.label == nil && $0.billId == nil }
            let total = blank.sum(\.spent)
            if total.cents >= 50_000 {
                out.append(Advice(kind: .unlabeled, title: "\(BRL.rounded(total)) em Pix pra \(p.name) sem rótulo",
                                  body: "São \(blank.count) Pix neste mês. Dizer o que foi mesada, fatura ou casa deixa o plano mais certo.",
                                  impact: Money(cents: 20_000)))
            }
        }
        return out.sorted { $0.impact > $1.impact }
    }
}
