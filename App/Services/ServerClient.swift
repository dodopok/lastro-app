import Foundation
import LastroKit

/// Onde mora a versão web e a chave deste iPhone para falar com ela.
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

        var errorDescription: String? {
            switch self {
            case .address: "Esse endereço não parece certo. Copie do navegador, começando com https."
            case .signedOut: "A versão web pediu pra entrar de novo."
            case .offline: "Não consegui falar com a versão web agora. Tento de novo depois."
            case .format: "A versão web respondeu algo que eu não entendi."
            case .refused(let text): text
            }
        }
    }

    struct Banks: Decodable, Sendable { var error: String? }

    struct Status: Decodable, Sendable {
        var rev: Int
        var pluggy: Banks?
    }

    struct Copy: Decodable, Sendable {
        var rev: Int
        var data: AppData?
    }

    private struct Login: Decodable { var token: String }
    private struct Problem: Decodable { var error: String }
    struct Read: Decodable, Sendable {
        struct Result: Decodable, Sendable { var added: Int; var error: String? }
        var result: Result
    }

    private struct LoginBody: Encodable { var password, device: String }
    private struct PushBody: Encodable { var base: Int; var data: AppData }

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

    func status() async throws -> Status { try await call("GET", "/api/estado") }

    /// Sem novidade, volta só o número da versão.
    func pull(since rev: Int) async throws -> Copy { try await call("GET", "/api/dados?rev=\(rev)") }

    /// Se outro aparelho mudou algo no meio, volta com as duas mudanças juntas.
    func push(_ data: AppData, base: Int) async throws -> Copy { try await call("PUT", "/api/dados", PushBody(base: base, data: data)) }

    func connect(_ keys: PluggyKeys) async throws { let _: Status = try await call("POST", "/api/pluggy", keys, timeout: 90) }
    func disconnect() async throws { let _: Status = try await call("DELETE", "/api/pluggy") }
    func sync() async throws -> Read { try await call("POST", "/api/sync", timeout: 90) }
    func leave() async throws { let _: [String: String] = try await call("POST", "/api/sair") }

    private func call<T: Decodable>(_ method: String, _ path: String, _ body: (any Encodable & Sendable)? = nil, timeout: TimeInterval? = nil) async throws -> T {
        guard let url = URL(string: key.address + path) else { throw Failure.address }
        var r = URLRequest(url: url)
        r.httpMethod = method
        if let timeout { r.timeoutInterval = timeout }
        if !key.token.isEmpty { r.setValue("Bearer \(key.token)", forHTTPHeaderField: "Authorization") }
        r.setValue("1", forHTTPHeaderField: "X-Lastro")
        let e = JSONEncoder(), d = JSONDecoder()
        e.dateEncodingStrategy = .iso8601
        d.dateDecodingStrategy = .iso8601
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try e.encode(body)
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
            if let p = try? d.decode(Problem.self, from: data) { throw Failure.refused(p.error) }
            throw code >= 500 ? Failure.offline : Failure.format
        }
        do { return try d.decode(T.self, from: data) } catch { throw Failure.format }
    }
}
