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
    /// A versão web, quando está ligada. Aí é o servidor que lê o Meu Pluggy.
    private(set) var server: ServerKey?
    private(set) var serverError: String?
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
    private var exchanging: Task<Void, Never>?
    private var pushTimer: Task<Void, Never>?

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
            let web = Keychain.server()
            server = web
            hasKeys = Self.banksOn(web)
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

    /// `remote` é o que já veio do servidor e não precisa voltar para lá.
    private func set(_ d: AppData, remote: Bool = false) {
        data = d
        engine = Engine(d, today: fixedDay ?? Day(date: Date()))
        guard !frozen else { return }
        if server != nil, !remote {
            unsent = true
            pushSoon()
        }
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
    func flush() async {
        await saving?.value
        pushTimer?.cancel()
        await exchange()
    }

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
        server = Keychain.server()
        hasKeys = Self.banksOn(server)
        return true
    }

    /// Chamado quando o app volta: o dia pode ter virado.
    func wake() {
        reloadIfLocked()
        let now = fixedDay ?? Day(date: Date())
        if now != engine.today { engine = Engine(data, today: now) }
        guard !frozen else { return }
        if server != nil { Task { await exchange() } }
        guard data.settings.onboarded else { return }
        Notifier.plan(engine)
        if server == nil, hasKeys, data.settings.lastSync.map({ Date().timeIntervalSince($0) > 3 * 3600 }) ?? true {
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
        setDemo(true)
        change(undo: false) { $0 = DemoData.make(today: Day(date: Date())) }
    }

    /// Troca tudo pelos dados de um arquivo do Lastro.
    func replace(with d: AppData) {
        setDemo(false)
        change(undo: false) { $0 = d }
    }

    /// Apaga deste iPhone. O que está na versão web continua lá.
    func eraseAll() {
        forgetServer()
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
        if let server {
            try await ServerClient(server).connect(keys)
            banks(true)
            await exchange()
            return
        }
        let client = PluggyClient(keys)
        for id in keys.items { _ = try await client.item(id) }
        Keychain.write(keys)
        hasKeys = true
        await sync(manual: true)
    }

    func disconnect() {
        if let server {
            Task {
                do {
                    try await ServerClient(server).disconnect()
                    banks(false)
                    await exchange()
                    say("Meu Pluggy desligado")
                } catch { say(error.localizedDescription) }
            }
            return
        }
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
        guard !syncing, !frozen, reloadIfLocked() else { return }
        if server != nil { return await syncThroughServer(manual: manual) }
        guard let keys = Keychain.read() else { return }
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
        if manual { tell(added: result.added) }
    }

    private func tell(added: Int) {
        if let syncError { say(syncError) } else {
            say(added == 0 ? "Tudo em dia. Nada novo nos bancos" : added == 1 ? "1 lançamento novo" : "\(added) lançamentos novos")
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

    // MARK: Versão web

    enum Entry {
        case done
        /// Os dois lados têm dados. A pessoa escolhe qual fica.
        case choose(web: AppData, rev: Int, key: ServerKey)
    }

    /// Número da última versão que este iPhone e o servidor tinham em comum.
    private var rev: Int {
        get { UserDefaults.standard.integer(forKey: "servidor-versao") }
        set { UserDefaults.standard.set(newValue, forKey: "servidor-versao") }
    }

    /// Há mudança deste iPhone que o servidor ainda não tem.
    private var unsent: Bool {
        get { UserDefaults.standard.bool(forKey: "servidor-falta-mandar") }
        set { UserDefaults.standard.set(newValue, forKey: "servidor-falta-mandar") }
    }

    private static func banksOn(_ server: ServerKey?) -> Bool {
        server == nil ? Keychain.read() != nil : UserDefaults.standard.bool(forKey: "servidor-bancos")
    }

    private func banks(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "servidor-bancos")
        hasKeys = on
        if !on { syncError = nil }
    }

    private var isBlank: Bool { isDemo || (data.transactions.isEmpty && data.bills.isEmpty && data.incomes.isEmpty) }

    /// Entra na versão web. Depois disso os dois lados andam juntos.
    func enterServer(_ address: String, password: String) async throws -> Entry {
        guard reloadIfLocked() else { throw ServerClient.Failure.offline }
        let key = try await ServerClient.enter(address, password: password, device: "iPhone")
        // A entrada venceu e a pessoa voltou para o mesmo lugar: continua de onde parou.
        if let server, server.address == key.address, rev > 0, try await ServerClient(key).status().rev >= rev {
            keep(key)
            await exchange()
            return .done
        }
        let web = try await ServerClient(key).pull(since: 0)
        if let d = web.data, !d.transactions.isEmpty || !d.bills.isEmpty || !d.incomes.isEmpty {
            guard isBlank else { return .choose(web: d, rev: web.rev, key: key) }
            await take(d, rev: web.rev, key: key)
        } else {
            await send(rev: web.rev, key: key)
        }
        return .done
    }

    /// Fica com os dados da versão web.
    func take(_ d: AppData, rev new: Int, key: ServerKey) async {
        forgetServer()
        setDemo(false)
        keep(key)
        await adopt(d, rev: new)
        await moveBanks()
    }

    /// Manda os dados deste iPhone para a versão web, no lugar dos que estão lá.
    func send(rev base: Int, key: ServerKey) async {
        forgetServer()
        if isDemo {
            setDemo(false)
            withAnimation(Motion.card) { set(AppData()) }
        }
        keep(key)
        rev = base
        unsent = true
        await exchange()
        await moveBanks()
    }

    /// Desistiu na hora de escolher.
    func giveUp(_ key: ServerKey) { Task { try? await ServerClient(key).leave() } }

    /// Volta a usar só neste iPhone. Os dados ficam nos dois lados.
    func leaveServer() {
        guard let server else { return }
        Task { try? await ServerClient(server).leave() }
        forgetServer()
        hasKeys = Self.banksOn(nil)
    }

    private func keep(_ key: ServerKey) {
        Keychain.write(key, .server)
        server = key
        serverError = nil
    }

    private func forgetServer() {
        pushTimer?.cancel()
        Keychain.delete(.server)
        server = nil
        serverError = nil
        for k in ["servidor-versao", "servidor-falta-mandar", "servidor-bancos"] { UserDefaults.standard.removeObject(forKey: k) }
    }

    private func setDemo(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "exemplo")
        isDemo = on
    }

    /// Os códigos do Meu Pluggy passam para o servidor, que lê os bancos mesmo com o app fechado.
    private func moveBanks() async {
        guard let server else { return }
        if let s = try? await ServerClient(server).status(), s.pluggy != nil {
            banks(true)
            Keychain.delete()
        } else if let keys = Keychain.read() {
            do {
                try await ServerClient(server).connect(keys)
                Keychain.delete()
                banks(true)
                await exchange()
            } catch {
                banks(false)
                say("Entrei na versão web, mas os bancos precisam ser ligados de novo.")
            }
        } else {
            banks(false)
        }
    }

    /// Junta várias mudanças seguidas num envio só.
    private func pushSoon() {
        pushTimer?.cancel()
        pushTimer = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await exchange()
        }
    }

    /// Manda o que mudou aqui e traz o que mudou lá. Uma conversa por vez.
    func exchange() async {
        while let running = exchanging { await running.value }
        guard let server, !frozen, !isDemo, !locked else { return }
        let t = Task {
            await talk(to: server)
            exchanging = nil
        }
        exchanging = t
        await t.value
    }

    private func talk(to key: ServerKey) async {
        let client = ServerClient(key)
        do {
            for _ in 0..<4 {
                let sent = version, answer = unsent ? try await client.push(data, base: rev) : try await client.pull(since: rev)
                guard server == key else { return }
                // Mudou algo aqui durante a conversa: repete com a mesma base, e o servidor junta tudo.
                guard sent == version else { continue }
                if let d = answer.data { await adopt(d, rev: answer.rev) } else {
                    rev = answer.rev
                    unsent = false
                }
                serverError = nil
                break
            }
            let status = try await client.status()
            guard server == key else { return }
            banks(status.pluggy != nil)
            syncError = status.pluggy?.error
        } catch {
            guard server == key else { return }
            serverError = error.localizedDescription
        }
    }

    /// Põe no lugar o que veio do servidor. A versão só vale depois de gravada.
    private func adopt(_ d: AppData, rev new: Int) async {
        if d != data {
            undoData = nil
            if toast?.canUndo == true { toast = nil }
            withAnimation(Motion.card) { set(d, remote: true) }
        }
        let mine = version
        await saving?.value
        guard server != nil, mine == version else { return }
        rev = new
        unsent = false
    }

    private func syncThroughServer(manual: Bool) async {
        guard manual, hasKeys, let server else { return await exchange() }
        syncing = true
        defer { syncing = false }
        do {
            let r = try await ServerClient(server).sync().result
            await exchange()
            syncError = r.error
            tell(added: r.added)
        } catch {
            syncError = error.localizedDescription
            say(error.localizedDescription)
        }
    }
}
