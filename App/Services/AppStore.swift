import Foundation
import LastroKit
import Observation
import SwiftUI

/// Os dados do app e tudo que muda neles.
@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    struct Toast: Equatable {
        var id = UUID()
        var text: String
        var canUndo: Bool
    }

    private(set) var data: AppData
    private(set) var engine: Engine
    private(set) var toast: Toast?
    private(set) var syncing = false
    private(set) var syncError: String?
    private(set) var hasKeys: Bool
    /// Dados inventados, para conhecer o app.
    private(set) var isDemo: Bool

    /// Modo de fotos das telas: nada é gravado nem enviado.
    let frozen: Bool
    private let fixedDay: Day?
    private var locked = false
    private var undoData: AppData?
    private var version = 0
    private var saving: Task<Void, Never>?
    private var toastTimer: Task<Void, Never>?

    private init() {
        let args = ProcessInfo.processInfo.arguments
        frozen = args.contains("-fotos")
        fixedDay = args.firstIndex(of: "-dia").flatMap { args.indices.contains($0 + 1) ? Day(iso: args[$0 + 1]) : nil }
        let today = fixedDay ?? Day(date: Date())
        var d = AppData()
        if frozen {
            if !args.contains("-novo") { d = DemoData.make(today: today) }
            isDemo = false
            hasKeys = false
        } else {
            switch Vault.load() {
            case .fresh: break
            case .data(let saved): d = saved
            case .locked: locked = true
            }
            isDemo = UserDefaults.standard.bool(forKey: "exemplo")
            hasKeys = Keychain.read() != nil
        }
        data = d
        engine = Engine(d, today: today)
    }

    var today: Day { engine.today }

    // MARK: Mudar

    /// Muda os dados, refaz as contas e grava. Com texto, mostra o aviso com Desfazer.
    func change(_ message: String? = nil, undo: Bool = true, _ body: (inout AppData) -> Void) {
        guard reloadIfLocked() else { return }
        let before = data
        var d = data
        body(&d)
        guard d != before || message != nil else { return }
        undoData = undo && message != nil ? before : nil
        withAnimation(Motion.card) { set(d) }
        if let message { say(message, canUndo: undoData != nil) }
    }

    private func set(_ d: AppData) {
        data = d
        engine = Engine(d, today: fixedDay ?? Day(date: Date()))
        guard !frozen else { return }
        version += 1
        let v = version, before = saving
        saving = Task {
            await before?.value
            do { try await Vault.shared.save(d, version: v) } catch {
                say("Não consegui gravar. Veja se o iPhone tem espaço livre.")
            }
        }
        Notifier.plan(engine)
        Notifier.checkLimits(engine)
    }

    /// Espera a gravação terminar. Os atalhos rodam com o app fechado e podem ser cortados logo depois.
    func flush() async { await saving?.value }

    func undo() {
        guard let u = undoData else { return }
        undoData = nil
        withAnimation(Motion.card) {
            set(u)
            toast = nil
        }
    }

    func say(_ text: String, canUndo: Bool = false) {
        toastTimer?.cancel()
        let t = Toast(text: text, canUndo: canUndo)
        withAnimation(Motion.card) { toast = t }
        toastTimer = Task {
            try? await Task.sleep(for: .seconds(canUndo ? 5 : 3.2))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.card) { toast = nil }
            undoData = nil
        }
    }

    /// Logo depois de reiniciar o iPhone o arquivo ainda está fechado. Tenta de novo antes de mexer.
    @discardableResult
    func reloadIfLocked() -> Bool {
        guard locked else { return true }
        switch Vault.load() {
        case .locked: return false
        case .fresh: locked = false
        case .data(let d):
            locked = false
            data = d
            engine = Engine(d, today: fixedDay ?? Day(date: Date()))
        }
        hasKeys = Keychain.read() != nil
        return true
    }

    /// Chamado quando o app volta: o dia pode ter virado.
    func wake() {
        reloadIfLocked()
        let now = fixedDay ?? Day(date: Date())
        if now != engine.today { engine = Engine(data, today: now) }
        guard !frozen, data.settings.onboarded else { return }
        Notifier.plan(engine)
        if hasKeys, data.settings.lastSync.map({ Date().timeIntervalSince($0) > 3 * 3600 }) ?? true {
            Task { await sync() }
        }
    }

    // MARK: Nomes

    var partnerName: String { data.partner?.name ?? "Casal" }
    func name(_ c: Cat) -> String { c == .parceiro ? partnerName : c.name }
    func income(_ id: String?) -> Income? { data.incomes.first { $0.id == id } }
    func card(_ id: String?) -> Card? { data.cards.first { $0.id == id } }
    var anchor: Income? { income(data.settings.anchorIncomeId) ?? data.incomes.first }

    // MARK: Avisos do iPhone

    @discardableResult
    func register(notice text: String, at date: Date = Date()) -> Tx? {
        var t: Tx?
        change(undo: false) { t = $0.register(notice: text, at: date) }
        return t
    }

    @discardableResult
    func register(applePay amount: Money, merchant: String, card: String?) -> Tx? {
        var t: Tx?
        change(undo: false) { t = $0.register(applePay: amount, merchant: merchant, card: card, at: Date()) }
        return t
    }

    // MARK: Limites

    /// Limite escolhido no meio do mês só passa a valer no próximo, para não começar estourado.
    func setLimits(_ body: (inout [String: Money]) -> Void) {
        change {
            let had = engine.limitsActive
            body(&$0.limits)
            if !had, $0.settings.limitsFrom == nil { $0.settings.limitsFrom = engine.next.start }
        }
    }

    func setLimit(_ c: Cat, _ m: Money) { setLimits { $0[c.rawValue] = m } }

    func suggested(_ factor: Double) -> [String: Money] {
        Dictionary(uniqueKeysWithValues: Cat.flexible.map { c in
            (c.rawValue, Money(cents: Int((Double(engine.average(c).cents) * factor / 5_000).rounded()) * 5_000))
        })
    }

    // MARK: Começar, importar, exportar

    func useDemo() {
        UserDefaults.standard.set(true, forKey: "exemplo")
        isDemo = true
        change(undo: false) { $0 = DemoData.make(today: Day(date: Date())) }
    }

    /// Troca tudo pelos dados de um arquivo do Lastro.
    func replace(with d: AppData) {
        UserDefaults.standard.set(false, forKey: "exemplo")
        isDemo = false
        change(undo: false) { $0 = d }
    }

    func eraseAll() {
        Keychain.delete()
        hasKeys = false
        syncError = nil
        for k in ["exemplo", "limites-avisados"] { UserDefaults.standard.removeObject(forKey: k) }
        isDemo = false
        change(undo: false) { $0 = AppData() }
    }

    enum Incoming {
        case lastro(AppData)
        case statement([BankEntry], balance: Money?, name: String)
    }

    enum ImportError: LocalizedError {
        case unreadable, empty
        var errorDescription: String? {
            switch self {
            case .unreadable: "Não consegui abrir esse arquivo."
            case .empty: "Não achei lançamentos nesse arquivo. Aceito o arquivo do Lastro, OFX e CSV."
            }
        }
    }

    /// Lê um arquivo sem mudar nada ainda.
    nonisolated static func read(_ url: URL) throws -> Incoming {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let raw = try? Data(contentsOf: url) else { throw ImportError.unreadable }
        // `{}` e outros JSON abrem como dados vazios, então exige algo dentro.
        if let d = try? AppData.decode(raw), !d.transactions.isEmpty || !d.bills.isEmpty || !d.incomes.isEmpty { return .lastro(d) }
        guard let text = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) else { throw ImportError.unreadable }
        let isOFX = text.contains("<STMTTRN>")
        let entries = isOFX ? OFX.parse(text) : CSVStatement.parse(text)
        guard !entries.isEmpty else { throw ImportError.empty }
        return .statement(entries, balance: isOFX ? OFX.balance(text) : nil, name: url.deletingPathExtension().lastPathComponent)
    }

    /// Junta um extrato ou uma fatura ao que já existe.
    func add(_ entries: [BankEntry], balance: Money?, cardId: String?) {
        let toCard = cardId != nil
        // Fatura costuma trazer a compra com valor positivo.
        let flip = toCard && entries.filter { $0.amount.cents > 0 }.count > entries.count / 2
        let ready = entries.map { e in
            var e = e
            e.cardId = cardId
            if flip { e.amount = -e.amount }
            return e
        }
        var r = IngestResult()
        var d = data
        r = d.ingest(ready)
        if let balance, !toCard {
            let last = entries.map(\.day).max() ?? today
            // Saldo de arquivo só vale enquanto não há banco ligado.
            d.accounts.removeAll { $0.itemId == nil && $0.kind == .conta }
            if !d.accounts.contains(where: { $0.kind == .conta }) {
                d.accounts.append(BankAccount(id: "arquivo", name: "Conta", kind: .conta, balance: balance, balanceAt: last.date(hour: 23)))
            }
        }
        let text = r.added == 0 ? "Nada novo nesse arquivo" : r.added == 1 ? "1 lançamento novo" : "\(r.added) lançamentos novos"
        change(text) { $0 = d }
    }

    /// Arquivo com tudo, para guardar ou levar a outro iPhone.
    func export() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "Lastro \(today.iso).json")
        try data.encoded(pretty: true).write(to: url, options: .atomic)
        return url
    }

    // MARK: Meu Pluggy

    /// Testa os códigos antes de guardar.
    func connect(_ keys: PluggyKeys) async throws {
        let client = PluggyClient(keys)
        for id in keys.items { _ = try await client.item(id) }
        Keychain.write(keys)
        hasKeys = true
        await sync(manual: true)
    }

    func disconnect() {
        Keychain.delete()
        hasKeys = false
        syncError = nil
        change("Meu Pluggy desligado", undo: false) {
            $0.items = []
            for i in $0.accounts.indices { $0.accounts[i].itemId = nil }
        }
    }

    /// Cartões que o Meu Pluggy trouxe e que ainda não têm dono no app.
    var unlinkedCards: [BankAccount] {
        data.accounts.filter { a in a.kind == .cartao && !data.cards.contains { $0.accountId == a.id } }
    }

    func link(_ account: BankAccount, to cardId: String?) {
        change("Cartão ligado", undo: false) { d in
            if let i = d.cards.firstIndex(where: { $0.id == cardId }) {
                d.cards[i].accountId = account.id
                d.cards[i].closingDay = account.closingDay ?? d.cards[i].closingDay
                d.cards[i].dueDay = account.dueDay ?? d.cards[i].dueDay
            } else {
                d.cards.append(Card(name: account.name, closingDay: account.closingDay, dueDay: account.dueDay, accountId: account.id))
            }
        }
        Task { await sync(manual: true) }
    }

    func sync(manual: Bool = false) async {
        guard !syncing, !frozen, reloadIfLocked(), let keys = Keychain.read() else { return }
        syncing = true
        syncError = nil
        defer { syncing = false }
        let client = PluggyClient(keys)

        var items: [BankItem] = [], accounts: [BankAccount] = [], failure: Error?
        for id in keys.items {
            do {
                let item = try await client.item(id).bankItem
                let read = item.updatedAt ?? Date()
                accounts += try await client.accounts(item: id).map { $0.bankAccount(itemId: id, at: read) }
                items.append(item)
            } catch { failure = error }
        }
        guard !items.isEmpty else {
            syncError = failure?.localizedDescription ?? "Nenhum banco respondeu."
            if manual, let syncError { say(syncError) }
            return
        }
        change(undo: false) { Self.merge(items, accounts, into: &$0) }

        var entries: [BankEntry] = []
        for a in accounts {
            let card = data.cards.first { $0.accountId == a.id }
            if a.kind == .cartao, card == nil { continue }
            let last = data.transactions.filter { $0.accountId == a.id && $0.source == .banco }.map(\.day).max()
            // Volta dez dias porque banco às vezes lança com atraso.
            let from = last?.adding(days: -10) ?? today.adding(days: -100)
            do {
                entries += try await client.transactions(account: a.id, from: from).compactMap { $0.entry(accountId: a.id, cardId: card?.id) }
            } catch { failure = error }
        }
        var result = IngestResult()
        change(undo: false) { d in
            result = d.ingest(entries)
            if failure == nil { d.settings.lastSync = Date() }
        }
        syncError = failure?.localizedDescription
        guard manual else { return }
        if let syncError { say(syncError) } else {
            say(result.added == 0 ? "Tudo em dia. Nada novo nos bancos" : result.added == 1 ? "1 lançamento novo" : "\(result.added) lançamentos novos")
        }
    }

    static func merge(_ items: [BankItem], _ accounts: [BankAccount], into d: inout AppData) {
        for i in items {
            if let k = d.items.firstIndex(where: { $0.id == i.id }) { d.items[k] = i } else { d.items.append(i) }
        }
        // O saldo do arquivo de início dá lugar ao do banco.
        if accounts.contains(where: { $0.kind == .conta }) { d.accounts.removeAll { $0.itemId == nil && $0.kind == .conta } }
        for a in accounts {
            if let k = d.accounts.firstIndex(where: { $0.id == a.id }) { d.accounts[k] = a } else { d.accounts.append(a) }
            guard a.kind == .cartao else { continue }
            if let c = d.cards.firstIndex(where: { $0.accountId == a.id }) {
                d.cards[c].closingDay = a.closingDay ?? d.cards[c].closingDay
                d.cards[c].dueDay = a.dueDay ?? d.cards[c].dueDay
            } else {
                // Liga sozinho só quando um único cartão tem esse nome.
                let same = d.cards.indices.filter { d.cards[$0].accountId == nil && Norm.matches(a.name, [d.cards[$0].name]) }
                if same.count == 1 {
                    d.cards[same[0]].accountId = a.id
                    d.cards[same[0]].closingDay = a.closingDay ?? d.cards[same[0]].closingDay
                    d.cards[same[0]].dueDay = a.dueDay ?? d.cards[same[0]].dueDay
                }
            }
        }
    }
}
