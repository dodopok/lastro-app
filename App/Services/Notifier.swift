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

    /// Refaz os lembretes que o servidor montou. Eles tocam mesmo sem internet.
    static func plan(_ e: Engine) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for r in e.reading.reminders {
            if let at = r.at.first(where: { $0 > Date() }) { add(r.id, title: r.title, body: r.body, at: at) }
        }
        center.setBadgeCount(e.questions.count)
    }

    /// O que acabou de mudar: salário que caiu, dinheiro que não cobre o que vence, limite no fim. Cada um avisa uma vez.
    static func tell(_ e: Engine) {
        var told = UserDefaults.standard.stringArray(forKey: "avisados") ?? []
        let new = e.reading.news.filter { !told.contains($0.key) }
        guard !new.isEmpty else { return }
        for n in new { add(n.key, title: n.title, body: n.body, at: nil) }
        // O UserDefaults só aceita lista. Um Set aqui derruba o app.
        told = told.filter { $0.hasPrefix(e.current.key) } + new.map(\.key)
        UserDefaults.standard.set(told, forKey: "avisados")
    }

    static func clear() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.setBadgeCount(0)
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
