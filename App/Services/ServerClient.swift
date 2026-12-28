import Foundation
import LastroKit

/// Onde mora o servidor e a chave deste iPhone para falar com ele.
struct ServerKey: Codable, Equatable, Sendable {
    var address: String
    var token: String

    var host: String { URL(string: address)?.host() ?? address }

    /// Aceita o endereço como a pessoa copiar do navegador. Só com conexão segura.
    static func clean(_ text: String) -> String? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "https://" + s }
        guard let u = URLComponents(string: s), u.scheme?.lowercased() == "https", let host = u.host, host.contains(".") else { return nil }
        return "https://" + host.lowercased() + (u.port.map { ":\($0)" } ?? "")
    }
}

/// Conversa com o servidor da versão web.
actor ServerClient {
    enum Failure: LocalizedError, Equatable {
        case address, signedOut, offline, format, refused(String)
        /// O servidor entendeu o pedido e disse que ele não serve. Repetir dá no mesmo.
        case invalid(String)
        /// Os dados de exemplo não têm servidor.
        case example

        var errorDescription: String? {
            switch self {
            case .address: "Esse endereço não parece certo. Copie do navegador, começando com https."
            case .signedOut: "A versão web pediu pra entrar de novo."
            case .offline: "Não consegui falar com a versão web agora. Tento de novo depois."
            case .example: "No exemplo eu não faço essa conta. Entre com os seus dados."
            case .format: "A versão web respondeu algo que eu não entendi."
            case .refused(let text), .invalid(let text): text
            }
        }
    }

    /// Uma leitura e os bytes dela, que vão para o disco do jeito que vieram.
    struct Fresh: Sendable {
        var raw: Data
        var snapshot: Snapshot
    }

    enum Answer: Sendable {
        case same(Snapshot.Banks)
        case new(Fresh)
    }

    private struct Same: Decodable {
        var rev: Int?
        var banks: Snapshot.Banks
    }

    private struct Login: Decodable { var token: String }
    private struct Problem: Decodable { var error: String }
    struct Read: Decodable, Sendable {
        struct Result: Decodable, Sendable { var added: Int; var error: String? }
        var result: Result
    }

    private struct LoginBody: Encodable { var password, device: String }
    private struct PushBody: Encodable { var base: Int; var data: AppData }
    private struct UndoBody: Encodable { var before, after: Int }
    private struct AskBody: Encodable { var question: String; var args: [String: JSONValue] }
    /// Resposta que não interessa.
    private struct Done: Decodable {}

    private let key: ServerKey
    private let session: URLSession

    init(_ key: ServerKey) {
        self.key = key
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.httpShouldSetCookies = false
        session = URLSession(configuration: c)
    }

    static func enter(_ address: String, password: String, device: String) async throws -> ServerKey {
        guard let clean = ServerKey.clean(address) else { throw Failure.address }
        let client = ServerClient(ServerKey(address: clean, token: ""))
        do {
            let r: Login = try await client.call("POST", "/api/entrar", LoginBody(password: password, device: device))
            return ServerKey(address: clean, token: r.token)
        } catch Failure.signedOut {
            throw Failure.refused("Senha errada.")
        }
    }

    /// Os dados e as contas. Se nada mudou desde `mark`, volta só o estado dos bancos.
    func reading(mark: String?) async throws -> Answer {
        let raw = try await fetch("GET", "/api/app" + (mark.map { "?marca=\($0)" } ?? ""))
        let same: Same = try decode(raw)
        return same.rev == nil ? .same(same.banks) : .new(try fresh(raw))
    }

    func send(_ r: Ledger.Request) async throws -> (ChangeAnswer, Fresh) {
        let raw = switch r {
        case .change(_, let body): try await fetch("POST", "/api/app/mudar", body, timeout: 30)
        case .undo(_, let before, let after): try await fetch("POST", "/api/app/desfazer", UndoBody(before: before, after: after), timeout: 30)
        }
        return (try decode(raw), try fresh(raw))
    }

    func ask<T: Decodable>(_ question: String, _ args: [String: JSONValue]) async throws -> T {
        try await call("POST", "/api/app/perguntar", AskBody(question: question, args: args), timeout: 30)
    }

    /// Muda a lista de assinaturas e volta com as contas novas.
    func book(_ change: BookChange) async throws -> Fresh { try fresh(try await fetch("POST", "/api/assinaturas", change, timeout: 30)) }

    func notice(_ n: PendingNotice) async throws { let _: Done = try await call("POST", "/api/aviso", n) }

    /// O que uma versão antiga do app guardou só aqui. O servidor junta com o que já tem.
    func push(_ data: AppData, base: Int) async throws { let _: Done = try await call("PUT", "/api/dados", PushBody(base: base, data: data), timeout: 30) }

    func connect(_ keys: PluggyKeys) async throws { let _: Done = try await call("POST", "/api/pluggy", keys, timeout: 90) }
    func disconnect() async throws { let _: Done = try await call("DELETE", "/api/pluggy") }
    func sync() async throws -> Read { try await call("POST", "/api/sync", timeout: 90) }
    func leave() async throws { let _: Done = try await call("POST", "/api/sair") }

    private func call<T: Decodable>(_ method: String, _ path: String, _ body: (any Encodable & Sendable)? = nil, timeout: TimeInterval? = nil) async throws -> T {
        try decode(try await fetch(method, path, body, timeout: timeout))
    }

    private func decode<T: Decodable>(_ raw: Data) throws -> T {
        do { return try JSON.decoder.decode(T.self, from: raw) } catch { throw Failure.format }
    }

    private func fresh(_ raw: Data) throws -> Fresh { Fresh(raw: raw, snapshot: try decode(raw)) }

    private func fetch(_ method: String, _ path: String, _ body: (any Encodable & Sendable)? = nil, timeout: TimeInterval? = nil) async throws -> Data {
        guard let url = URL(string: key.address + path) else { throw Failure.address }
        var r = URLRequest(url: url)
        r.httpMethod = method
        if let timeout { r.timeoutInterval = timeout }
        if !key.token.isEmpty { r.setValue("Bearer \(key.token)", forHTTPHeaderField: "Authorization") }
        r.setValue("1", forHTTPHeaderField: "X-Lastro")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSON.encoder.encode(body)
        }
        let data: Data, code: Int
        do {
            let (raw, response) = try await session.data(for: r)
            data = raw
            code = (response as? HTTPURLResponse)?.statusCode ?? 0
        } catch is URLError {
            throw Failure.offline
        }
        if code == 401 { throw Failure.signedOut }
        guard (200..<300).contains(code) else {
            // O servidor explica em português. Uma página de erro da hospedagem não.
            if let p = try? JSON.decoder.decode(Problem.self, from: data) { throw code == 400 ? Failure.invalid(p.error) : Failure.refused(p.error) }
            throw code >= 500 ? Failure.offline : Failure.format
        }
        return data
    }
}
