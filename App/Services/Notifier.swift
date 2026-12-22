import Foundation
import LastroKit
import UserNotifications

/// Avisos do próprio Lastro. Poucos, e só quando dá para fazer algo.
enum Notifier {
    static func allowed() async -> Bool {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    @discardableResult
    static func ask() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Refaz os lembretes a partir dos dados de agora.
    static func plan(_ e: Engine) {
        let center = UNUserNotificationCenter.current()
        let due = e.data.bills.flatMap { b in ["conta-\(b.id)-0", "conta-\(b.id)-1", "conta-\(b.id)-7"] }
        center.removePendingNotificationRequests(withIdentifiers: ["conferir", "preparar", "autorizacao", "semana"] + due)
        for b in e.data.bills {
            // Na véspera, no dia e uma semana depois. Pagou, os três somem.
            guard let (c, day) = [e.pending(b), e.current, e.next].lazy.compactMap({ c in e.dueDate(of: b, in: c).map { (c, $0) } }).first(where: { e.state(of: b, in: $0.0) == .open && $0.1 >= e.today.adding(days: -7) }) else { continue }
            let value = e.amount(of: b, in: c)
            guard value.cents > 0 else { continue }
            add("conta-\(b.id)-1", title: "\(b.name) vence amanhã", body: "São \(BRL.format(value)).", at: day.adding(days: -1).date(hour: 10))
            add("conta-\(b.id)-0", title: "\(b.name) vence hoje", body: "São \(BRL.format(value)).", at: day.date(hour: 9))
            add("conta-\(b.id)-7", title: "\(b.name): venceu em \(day.long)", body: "Se já pagou, marque no Lastro.", at: day.adding(days: 7).date(hour: 10))
        }
        if e.data.settings.reminder, !e.data.transactions.isEmpty {
            let monday = e.today.adding(days: (8 - e.today.weekday) % 7 == 0 ? 7 : (8 - e.today.weekday) % 7)
            add("semana", title: "Veja como foi a sua semana", body: "O resumo do dia a dia e o que vence nos próximos dias.", at: monday.date(hour: 9))
        }
        let n = e.questions.count
        center.setBadgeCount(n)

        if e.data.settings.reminder, n > 0 {
            let at = next(hour: 21)
            add("conferir", title: n == 1 ? "1 coisa pra conferir" : "\(n) coisas pra conferir", body: "Leva menos de um minuto.", at: at)
        }
        if e.data.settings.reminder, e.data.plans[e.next.key]?.done != true, !e.data.incomes.isEmpty {
            let at = e.next.start.adding(days: -2).date(hour: 10)
            add("preparar", title: "Prepare \(e.next.name)", body: "O próximo salário cai em \(e.next.start.long). São 5 passos, já preenchidos.", at: at)
        }
        if let first = e.data.items.compactMap({ i in i.consentExpiresAt.map { ($0, i.name) } }).min(by: { $0.0 < $1.0 }) {
            add("autorizacao", title: "Renove o \(first.1) no Meu Pluggy", body: "A autorização vence em 15 dias. Sem ela, os gastos param de chegar.",
                at: first.0.addingTimeInterval(-15 * 86_400))
        }
    }

    /// O que acabou de mudar: salário que caiu, dinheiro que não cobre o que vence, limite no fim. Cada um avisa uma vez.
    static func checkNow(_ e: Engine) {
        var told = Set(UserDefaults.standard.stringArray(forKey: "avisados") ?? [])
        let before = told
        func once(_ key: String, _ title: String, _ body: String) {
            guard told.insert("\(e.current.key)|\(key)").inserted else { return }
            add(key, title: title, body: body, at: nil)
        }
        for i in e.data.incomes {
            let got = e.data.transactions.filter { $0.incomeId == i.id && !$0.ignored && $0.day == e.today }
            guard !got.isEmpty else { continue }
            let owed = e.open(in: e.current).filter { e.payer(of: $0, in: e.current)?.id == i.id }.sum { e.amount(of: $0, in: e.current) }
            once("caiu-\(i.id)-\(e.today)", "\(i.name) caiu: \(BRL.rounded(got.sum(\.amount)))",
                 owed.cents > 0 ? "Separe \(BRL.rounded(owed)) pras contas desta entrada antes de gastar." : "Já entrou no plano do mês.")
        }
        for a in e.alerts where a.kind == .short || (a.kind == .pace && e.data.settings.limitAlert) { once(a.id, a.title, a.body) }
        if e.data.settings.limitAlert {
            for l in e.lines(in: e.current) where l.isLimit && l.reference.cents > 0 && l.over.cents > 0 {
                once("passou-\(l.category.rawValue)", "\(l.category.name) passou do limite",
                     "Foram \(BRL.rounded(l.spent)) de \(BRL.rounded(l.reference)). Dá pra compensar em outra categoria até \(e.next.start.long).")
            }
        }
        // O UserDefaults só aceita lista. Um Set aqui derruba o app.
        if told != before { UserDefaults.standard.set(Array(told.filter { $0.hasPrefix(e.current.key) }), forKey: "avisados") }
    }

    private static func next(hour: Int) -> Date {
        let today = Day(date: Date()).date(hour: hour)
        return today > Date() ? today : Day(date: Date()).adding(days: 1).date(hour: hour)
    }

    private static func add(_ id: String, title: String, body: String, at: Date?) {
        if let at, at <= Date() { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        let trigger = at.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0.timeIntervalSinceNow), repeats: false) }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }
}
