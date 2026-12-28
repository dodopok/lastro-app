import Foundation
import LastroKit
import Observation
import SwiftUI

/// O que o app mostra: a última leitura do servidor, com as mudanças que ainda estão indo para lá.
/// Quem guarda os dados e faz as contas é o servidor. Aqui nada é calculado.
@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    struct Toast: Equatable {
        var id = UUID()
        var text: String
        var canUndo: Bool
    }

    private(set) var data = AppData()
    private(set) var engine: Engine
    private(set) var toast: Toast?
    private(set) var syncing = false
    private(set) var syncError: String?
    /// O Meu Pluggy está ligado no servidor.
    private(set) var hasKeys = false
    private(set) var server: ServerKey?
    private(set) var serverError: String?
    private(set) var signedOut = false
    /// Já chegou alguma leitura do servidor.
    private(set) var hasReading = false
    /// A última vez que o servidor confirmou o que está na tela.
    private(set) var readAt: Date?
    /// Avisos do banco guardados aqui, esperando a internet.
    private(set) var pendingNotices: [PendingNotice] = []
    /// Dados inventados, para conhecer o app. Nada é gravado nem enviado.
    private(set) var isDemo: Bool

    /// Modo de fotos das telas: nada é gravado nem enviado.
    let frozen: Bool
    private var locked = false
    private var ledger = Ledger(AppData())
    private var reading: Reading
    private var mark: String?
    /// O passo que o Desfazer volta, e o que a tela mostrava antes dele.
    private var undoing: (step: Int?, before: AppData)?
    private var answers: [Int: CheckedContinuation<ChangeAnswer, Error>] = [:]
    /// Conta os envios, para não pôr na tela uma leitura pedida antes de uma mudança.
    private var moves = 0
    private var version = 0
    private var saving: Task<Void, Never>?
    private var toastTimer: Task<Void, Never>?
    private var refreshing: Task<Void, Never>?
    private var pumping: Task<Void, Never>?
    private var delivering: Task<Void, Never>?
    private var refusedNotices: Set<String> = []
    private let box = NoticeBox(folder: Vault.folder.appendingPathComponent("avisos", isDirectory: true))

    private init() {
        let args = ProcessInfo.processInfo.arguments, blank = Engine(blank: Day(date: Date()))
        frozen = args.contains("-fotos")
        engine = blank
        reading = blank.reading
        isDemo = frozen ? !args.contains("-novo") : UserDefaults.standard.bool(forKey: "exemplo")
        if isDemo {
            loadExample()
            if !frozen { Vault.deleteOld() }
        } else if !frozen { load() }
    }

    /// Hoje de verdade. No exemplo, o dia do exemplo.
    var today: Day { isDemo || frozen ? engine.today : Day(date: Date()) }
    /// Entrou no servidor, mas a primeira leitura ainda não chegou.
    var waiting: Bool { server != nil && !hasReading && !isDemo }
    /// O que está na tela pode ter mudado, porque o servidor não respondeu.
    var isStale: Bool { server != nil && hasReading && serverError != nil }

    // MARK: Guardar e abrir

    private func load() {
        server = Keychain.server()
        switch Vault.load() {
        case .fresh: locked = false
        case .locked: locked = true
        case .reading(let s):
            locked = false
            // Sem a entrada no servidor, a leitura não tem dono.
            guard server != nil else { break }
            put(s)
            readAt = UserDefaults.standard.object(forKey: "servidor-contato") as? Date
        }
        pendingNotices = box.waiting
    }

    private func loadExample() {
        guard let url = Bundle.main.url(forResource: "exemplo", withExtension: "json"), let raw = try? Data(contentsOf: url), let s = try? Snapshot.decode(raw) else { return }
        put(s)
    }

    /// Logo depois de reiniciar o iPhone o arquivo ainda está fechado. Tenta de novo antes de mexer.
    @discardableResult
    func reloadIfLocked() -> Bool {
        if locked { load() }
        return !locked
    }

    private func put(_ s: Snapshot) {
        ledger.replace(s.data)
        reading = s.view
        mark = s.mark
        hasReading = true
        hasKeys = s.banks.on
        syncError = s.banks.error
        show()
    }

    private func show() {
        data = ledger.shown
        engine = Engine(data, reading: reading)
    }

    /// Põe na tela e guarda, para abrir sem internet.
    private func adopt(_ f: ServerClient.Fresh) {
        withAnimation(Motion.card) { put(f.snapshot) }
        contact()
        version += 1
        let v = version, before = saving
        saving = Task {
            await before?.value
            do {
                try await Vault.shared.save(f.raw, version: v)
                // As versões antigas do app guardavam os dados neste arquivo. Agora eles moram no servidor.
                if !UserDefaults.standard.bool(forKey: "servidor-falta-mandar") { Vault.deleteOld() }
            } catch {
                say("Não consegui guardar a leitura. Veja se o iPhone tem espaço livre.")
            }
        }
        Notifier.plan(engine)
        Notifier.tell(engine)
    }

    private func contact() {
        readAt = Date()
        serverError = nil
        signedOut = false
        UserDefaults.standard.set(readAt, forKey: "servidor-contato")
    }

    private func failed(_ error: Error) {
        serverError = error.localizedDescription
        signedOut = (error as? ServerClient.Failure) == .signedOut
    }

    // MARK: Mudar

    /// Mostra a mudança na hora e manda para o servidor, que devolve as contas novas. Com texto, mostra o aviso com Desfazer.
    /// `body` pode rodar mais de uma vez, então precisa dar sempre o mesmo resultado: nada de criar id lá dentro.
    func change(_ message: String? = nil, undo: Bool = true, action: Action? = nil, _ body: @escaping (inout AppData) -> Void = { _ in }) {
        guard reloadIfLocked() else { return }
        let before = data
        var d = data
        body(&d)
        guard d != before || action != nil else {
            if let message { say(message) }
            return
        }
        if isDemo || frozen {
            guard d != before else { return say("No exemplo, isso não muda nada.") }
            ledger.replace(d)
            undoing = undo && message != nil ? (nil, before) : nil
        } else {
            guard server != nil else { return say("Entre na versão web primeiro.") }
            let id = ledger.add(action: action, alone: message != nil, body)
            undoing = undo && message != nil ? (id, before) : nil
        }
        withAnimation(Motion.card) {
            data = d
            engine = engine.with(d)
        }
        if let message { say(message, canUndo: undoing != nil) }
        pump()
    }

    /// Uma ação que só faz sentido depois da resposta.
    private func perform(_ action: Action) async throws -> (answer: ChangeAnswer, step: Int) {
        guard !isDemo, !frozen, reloadIfLocked() else { throw ServerClient.Failure.example }
        guard server != nil else { throw ServerClient.Failure.signedOut }
        let id = ledger.add(action: action) { _ in }
        let answer = try await withCheckedThrowingContinuation { c in
            answers[id] = c
            pump()
        }
        return (answer, id)
    }

    func undo() {
        guard let u = undoing else { return }
        undoing = nil
        withAnimation(Motion.card) {
            toast = nil
            if let id = u.step { ledger.undo(id, showing: u.before) } else { ledger.replace(u.before) }
            show()
        }
        pump()
    }

    /// Manda o que está na fila, um pedido por vez.
    private func pump() {
        guard pumping == nil, !isDemo, !frozen, !ledger.steps.isEmpty, let server else { return }
        pumping = Task {
            let ok = await send(to: server)
            pumping = nil
            if ok { pump() } else { Task { await refresh() } }
        }
    }

    private func send(to key: ServerKey) async -> Bool {
        let client = ServerClient(key)
        do {
            while let r = try ledger.next() {
                moves += 1
                let (change, fresh) = try await client.send(r)
                moves += 1
                guard server == key else { return true }
                ledger.accept(r.ids, data: fresh.snapshot.data, before: change.before, after: change.rev)
                adopt(fresh)
                for id in r.ids { answers.removeValue(forKey: id)?.resume(returning: change) }
            }
            return true
        } catch {
            moves += 1
            guard server == key else { return true }
            let asked = !answers.isEmpty
            dropAll(error)
            withAnimation(Motion.card) { show() }
            if case ServerClient.Failure.invalid = error {} else { failed(error) }
            // Quem está esperando a resposta mostra o erro no lugar certo.
            if !asked { say(Self.lost(error)) }
            return false
        }
    }

    private static func lost(_ error: Error) -> String {
        switch error as? ServerClient.Failure {
        case .offline: "Sem internet agora, então a mudança não foi gravada."
        case .signedOut: "A mudança não foi gravada. Entre de novo na versão web."
        default: error.localizedDescription
        }
    }

    private func dropAll(_ error: Error) {
        ledger.drop()
        undoing = nil
        let waiting = answers.values
        answers = [:]
        for c in waiting { c.resume(throwing: error) }
    }

    func say(_ text: String, canUndo: Bool = false) {
        toastTimer?.cancel()
        let t = Toast(text: text, canUndo: canUndo)
        withAnimation(Motion.card) { toast = t }
        toastTimer = Task {
            try? await Task.sleep(for: .seconds(canUndo ? 5 : 3.2))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.card) { toast = nil }
            undoing = nil
        }
    }

    // MARK: Ler

    /// Traz a leitura mais nova. Uma por vez.
    func refresh() async {
        while let running = refreshing { await running.value }
        guard let server, !frozen, !isDemo, reloadIfLocked() else { return }
        let t = Task {
            await read(from: server)
            refreshing = nil
        }
        refreshing = t
        await t.value
    }

    private func read(from key: ServerKey) async {
        let client = ServerClient(key)
        do {
            try await sendOldFile(client)
            await deliverNotices()
            for _ in 0..<4 {
                await settle()
                let n = moves, answer = try await client.reading(mark: hasReading ? mark : nil)
                guard server == key else { return }
                // Uma mudança saiu durante a conversa: esta leitura já nasceu velha.
                guard n == moves else { continue }
                switch answer {
                case .same(let banks):
                    hasKeys = banks.on
                    syncError = banks.error
                    contact()
                case .new(let f): adopt(f)
                }
                return
            }
        } catch {
            guard server == key else { return }
            failed(error)
        }
    }

    /// Chamado quando o app volta: o dia pode ter virado e os outros aparelhos podem ter mudado algo.
    func wake() {
        guard !frozen, !isDemo, reloadIfLocked() else { return }
        Task { await refresh() }
    }

    /// Espera o que está indo para o servidor.
    private func settle() async { while let p = pumping { await p.value } }

    /// Os atalhos rodam com o app fechado e podem ser cortados logo depois.
    func flush() async {
        await settle()
        await deliverNotices()
        await saving?.value
    }

    // MARK: Avisos do banco

    enum Delivery { case sent, kept, refused }

    /// Guarda o aviso antes de tentar mandar. Sem internet, ele fica aqui e vai depois, com a hora em que chegou.
    func note(_ n: PendingNotice) async throws -> Delivery {
        reloadIfLocked()
        try box.put(n)
        pendingNotices = box.waiting
        await refresh()
        if refusedNotices.remove(n.id) != nil { return .refused }
        return pendingNotices.contains { $0.id == n.id } ? .kept : .sent
    }

    private func deliverNotices() async {
        while let running = delivering { await running.value }
        guard let server, !frozen, !isDemo else { return }
        let t = Task {
            await deliver(ServerClient(server))
            delivering = nil
        }
        delivering = t
        await t.value
    }

    private func deliver(_ client: ServerClient) async {
        sending: for n in box.waiting {
            do {
                try await client.notice(n)
                box.remove(n.id)
            } catch ServerClient.Failure.invalid {
                // Não é um valor nem um aviso que dê para ler. Mandar de novo daria no mesmo.
                refusedNotices.insert(n.id)
                box.remove(n.id)
            } catch ServerClient.Failure.offline {
                break sending
            } catch ServerClient.Failure.signedOut {
                break sending
            } catch {}
        }
        pendingNotices = box.waiting
    }

    // MARK: Nomes

    var partnerName: String { data.partner?.name ?? "Casal" }
    func name(_ c: Cat) -> String { c == .parceiro ? partnerName : c.name }
    func income(_ id: String?) -> Income? { data.incomes.first { $0.id == id } }
    func card(_ id: String?) -> Card? { data.cards.first { $0.id == id } }
    var anchor: Income? { income(data.settings.anchorIncomeId) ?? data.incomes.first }

    // MARK: Limites

    /// Limite escolhido no meio do mês só passa a valer no próximo, para não começar estourado.
    func setLimits(_ body: @escaping (inout [String: Money]) -> Void) {
        let had = engine.limitsActive, start = engine.next.start
        change {
            body(&$0.limits)
            if !had, $0.settings.limitsFrom == nil { $0.settings.limitsFrom = start }
        }
    }

    func setLimit(_ c: Cat, _ m: Money) { setLimits { $0[c.rawValue] = m } }

    // MARK: Assinaturas

    /// Elas moram no servidor, fora dos dados: a mudança vai direto e volta com o calendário novo.
    func book(_ change: BookChange, _ message: String) async throws {
        let web = try client()
        await settle()
        moves += 1
        let n = moves, key = server, fresh = try await web.book(change)
        guard server == key else { return }
        // Outra mudança saiu enquanto esta ia: lê de novo em vez de voltar atrás na tela.
        if n == moves { adopt(fresh) } else { await refresh() }
        say(message)
    }

    // MARK: Perguntas ao servidor

    private func client() throws -> ServerClient {
        guard !isDemo, !frozen else { throw ServerClient.Failure.example }
        guard let server else { throw ServerClient.Failure.signedOut }
        return ServerClient(server)
    }

    func canBuy(_ amount: Money, times: Int) async throws -> Engine.Purchase? {
        engine.purchase(try await client().ask("comprar", ["amount": .int(amount.cents), "times": .int(times)]))
    }

    /// O que já está anotado e pode ser este mesmo recebimento.
    func noted(incomeId: String?, amount: Money, day: Day) async throws -> NotedAnswer.Noted? {
        let a: NotedAnswer = try await client().ask("recebi", ["incomeId": incomeId.map { .string($0) } ?? .null, "amount": .int(amount.cents), "day": .string(day.iso)])
        return a.noted
    }

    /// O mesmo Pix com outro valor.
    func code(_ old: String, amount: Money) async throws -> String? {
        let a: CodeAnswer = try await client().ask("pix", ["code": .string(old), "amount": .int(amount.cents)])
        return a.code
    }

    func read(key text: String) async throws -> [KeyAnswer.Option] {
        let a: KeyAnswer = try await client().ask("chave", ["text": .string(text)])
        return a.options
    }

    func read(notice text: String) async throws -> NoticeAnswer.Notice? {
        let a: NoticeAnswer = try await client().ask("aviso", ["text": .string(text)])
        return a.notice
    }

    func read(items text: String, month: String) async throws -> [Bill.Item] {
        let a: ItemsAnswer = try await client().ask("compras", ["text": .string(text), "month": .string(month)])
        return a.items
    }

    // MARK: Começar, importar, exportar

    func useDemo() {
        setDemo(true)
        loadExample()
    }

    /// Um arquivo que a pessoa escolheu, com o que há dentro. Nada muda ainda.
    struct Incoming: Sendable {
        var name: String
        var text: String
        var content: FileAnswer
    }

    enum ImportError: LocalizedError {
        case unreadable
        var errorDescription: String? { "Não consegui abrir esse arquivo." }
    }

    func look(at url: URL) async throws -> Incoming {
        let text = try await Task.detached { try Self.text(of: url) }.value
        return Incoming(name: url.deletingPathExtension().lastPathComponent, text: text, content: try await client().ask("arquivo", ["text": .string(text)]))
    }

    nonisolated private static func text(of url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let raw = try? Data(contentsOf: url), let text = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) else { throw ImportError.unreadable }
        return text
    }

    /// Troca tudo pelos dados de um arquivo do Lastro. `start` volta para o passo a passo do começo.
    func replace(with f: Incoming, start: Bool = false) async -> Bool {
        do {
            _ = try await perform(.replace(text: f.text, start: start))
            say("\(f.content.transactions) lançamentos no lugar")
            return true
        } catch {
            say(Self.lost(error))
            return false
        }
    }

    /// Junta um extrato ou uma fatura ao que já existe.
    func add(_ f: Incoming, cardId: String?) async -> Bool {
        let before = data
        do {
            let r = try await perform(.statement(text: f.text, cardId: cardId)), n = r.answer.result?.added ?? 0
            undoing = (r.step, before)
            say(n == 0 ? "Nada novo nesse arquivo" : n == 1 ? "1 lançamento novo" : "\(n) lançamentos novos", canUndo: true)
            return true
        } catch {
            say(Self.lost(error))
            return false
        }
    }

    /// Arquivo com tudo, para guardar uma cópia.
    func export() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "Lastro \(today.iso).json")
        try data.encoded(pretty: true).write(to: url, options: .atomic)
        return url
    }

    // MARK: Meu Pluggy

    /// O servidor testa os códigos antes de guardar.
    func connect(_ keys: PluggyKeys) async throws {
        try await client().connect(keys)
        await refresh()
    }

    func disconnect() {
        Task {
            do {
                try await client().disconnect()
                await refresh()
                say("Meu Pluggy desligado")
            } catch { say(error.localizedDescription) }
        }
    }

    func link(_ account: BankAccount, to cardId: String?) {
        let new = Card(name: account.name, closingDay: account.closingDay, dueDay: account.dueDay, accountId: account.id)
        change("Cartão ligado", undo: false) { d in
            if let i = d.cards.firstIndex(where: { $0.id == cardId }) {
                d.cards[i].accountId = account.id
                d.cards[i].closingDay = account.closingDay ?? d.cards[i].closingDay
                d.cards[i].dueDay = account.dueDay ?? d.cards[i].dueDay
            } else {
                d.cards.append(new)
            }
        }
        Task {
            await settle()
            await sync(manual: true)
        }
    }

    /// Com `manual`, o servidor vai aos bancos agora. Sem, só traz o que ele já tem.
    func sync(manual: Bool = false) async {
        guard !syncing, !frozen, !isDemo, reloadIfLocked(), let server else { return }
        guard manual, hasKeys else {
            await refresh()
            if manual, let serverError { say(serverError) }
            return
        }
        syncing = true
        defer { syncing = false }
        do {
            let r = try await ServerClient(server).sync().result
            await refresh()
            say(r.error ?? (r.added == 0 ? "Tudo em dia. Nada novo nos bancos" : r.added == 1 ? "1 lançamento novo" : "\(r.added) lançamentos novos"))
        } catch {
            if (error as? ServerClient.Failure) == .offline || (error as? ServerClient.Failure) == .signedOut { failed(error) } else { syncError = error.localizedDescription }
            say(error.localizedDescription)
        }
    }

    // MARK: Entrar e sair

    enum Entry {
        case done
        /// Este iPhone tem dados de uma versão antiga do app, e a web também tem. A pessoa escolhe qual fica.
        case choose(web: Int, mine: Int, key: ServerKey)
    }

    func enterServer(_ address: String, password: String) async throws -> Entry {
        guard reloadIfLocked() else { throw ServerClient.Failure.offline }
        let key = try await ServerClient.enter(address, password: password, device: "iPhone")
        // A entrada venceu e a pessoa voltou para o mesmo lugar: continua de onde parou.
        if let server, server.address == key.address {
            keep(key)
            await refresh()
            if !hasReading, let serverError { throw ServerClient.Failure.refused(serverError) }
            return .done
        }
        if server == nil, !isDemo, let old = Vault.old(), !old.isBlank {
            guard case .new(let web) = try await ServerClient(key).reading(mark: nil) else { throw ServerClient.Failure.format }
            guard web.snapshot.data.isBlank else { return .choose(web: web.snapshot.data.transactions.count, mine: old.transactions.count, key: key) }
            try await sendMine(key)
            return .done
        }
        try await take(key)
        return .done
    }

    /// Fica com os dados do servidor.
    func take(_ key: ServerKey) async throws {
        guard case .new(let web) = try await ServerClient(key).reading(mark: nil) else { throw ServerClient.Failure.format }
        forget()
        setDemo(false)
        keep(key)
        adopt(web)
        await moveBanks(key)
        await deliverNotices()
        await refresh()
    }

    /// Manda os dados que uma versão antiga do app guardou aqui, no lugar dos que estão lá.
    func sendMine(_ key: ServerKey) async throws {
        guard let old = Vault.old() else { return try await take(key) }
        let client = ServerClient(key)
        guard case .new(let web) = try await client.reading(mark: nil) else { throw ServerClient.Failure.format }
        try await client.push(old, base: web.snapshot.rev)
        try await take(key)
    }

    /// Desistiu na hora de escolher.
    func giveUp(_ key: ServerKey) { Task { try? await ServerClient(key).leave() } }

    /// Sai deste iPhone. Os dados continuam no servidor, e um aviso que ainda não foi mandado espera a próxima entrada.
    func leaveServer() {
        if let server { Task { try? await ServerClient(server).leave() } }
        forget()
        setDemo(false)
        for k in ["avisados"] { UserDefaults.standard.removeObject(forKey: k) }
        Notifier.clear()
    }

    private func keep(_ key: ServerKey) {
        Keychain.write(key, .server)
        server = key
        serverError = nil
        signedOut = false
    }

    private func forget() {
        Keychain.delete(.server)
        server = nil
        serverError = nil
        signedOut = false
        hasKeys = false
        syncError = nil
        readAt = nil
        mark = nil
        hasReading = false
        dropAll(CancellationError())
        let blank = Engine(blank: Day(date: Date()))
        ledger = Ledger(AppData())
        reading = blank.reading
        withAnimation(Motion.card) { show() }
        version += 1
        let v = version, before = saving
        saving = Task {
            await before?.value
            await Vault.shared.erase(version: v)
        }
        for k in ["servidor-contato", "servidor-versao", "servidor-falta-mandar", "servidor-bancos"] { UserDefaults.standard.removeObject(forKey: k) }
    }

    private func setDemo(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "exemplo")
        isDemo = on
    }

    // MARK: Vindo de uma versão antiga do app

    /// Até a build 7 o iPhone guardava os dados e mandava depois. O que faltou mandar vai antes da primeira leitura, e o servidor junta.
    private func sendOldFile(_ client: ServerClient) async throws {
        let u = UserDefaults.standard
        guard u.bool(forKey: "servidor-falta-mandar") else { return }
        if let old = Vault.old() { try await client.push(old, base: u.integer(forKey: "servidor-versao")) }
        u.removeObject(forKey: "servidor-falta-mandar")
    }

    /// Os códigos do Meu Pluggy que uma versão antiga guardou aqui passam para o servidor.
    private func moveBanks(_ key: ServerKey) async {
        guard let keys = Keychain.read() else { return }
        if !hasKeys {
            do { try await ServerClient(key).connect(keys) } catch { return say("Entrei, mas os bancos precisam ser ligados de novo.") }
        }
        Keychain.delete()
    }
}

extension AppData {
    var isBlank: Bool { transactions.isEmpty && bills.isEmpty && incomes.isEmpty }
}
