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
        center.removePendingNotificationRequests(withIdentifiers: ["conferir", "preparar", "autorizacao"])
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

    /// Avisa uma vez quando uma categoria passa de 80% e outra quando passa do limite.
    static func checkLimits(_ e: Engine) {
        guard e.data.settings.limitAlert, e.limitsActive else { return }
        var told = Set(UserDefaults.standard.stringArray(forKey: "limites-avisados") ?? [])
        let before = told
        for l in e.lines(in: e.current) where l.isLimit && l.reference.cents > 0 {
            let base = "\(e.current.key)-\(l.category.rawValue)-"
            if l.progress > 1, !told.contains(base + "100") {
                told.formUnion([base + "100", base + "80"])
                add(base, title: "\(l.category.name) passou do limite", body: "Foram \(BRL.rounded(l.spent)) de \(BRL.rounded(l.reference)). Dá pra compensar em outra categoria.", at: nil)
            } else if l.progress >= 0.8, l.progress <= 1, !told.contains(base + "80") {
                told.insert(base + "80")
                add(base, title: "\(l.category.name) está perto do limite", body: "Restam \(BRL.rounded(-l.over)) até \(e.next.start.long).", at: nil)
            }
        }
        if told != before { UserDefaults.standard.set(told.filter { $0.hasPrefix(e.current.key) }, forKey: "limites-avisados") }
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
