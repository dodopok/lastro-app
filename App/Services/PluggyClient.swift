import Foundation
import LastroKit

/// Conversa com o Meu Pluggy. Só lê.
actor PluggyClient {
    enum Failure: LocalizedError, Equatable {
        case keys, item(String), offline, server(Int), format

        var errorDescription: String? {
            switch self {
            case .keys: "O Meu Pluggy não aceitou os códigos. Confira o Client ID e o Client Secret."
            case .item(let id): "Não achei o banco \(id.prefix(8)). Confira o ID e se ele está liberado no Acesso à API."
            case .offline: "Sem internet agora. Tento de novo depois."
            case .server(let code): "O Meu Pluggy não respondeu direito (erro \(code)). Tente daqui a pouco."
            case .format: "O Meu Pluggy mandou algo que eu não entendi."
            }
        }
    }

    private let keys: PluggyKeys
    private let session: URLSession
    private var apiKey: String?
    private static let root = "https://api.pluggy.ai"

    init(_ keys: PluggyKeys) {
        self.keys = keys
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 25
        session = URLSession(configuration: c)
    }

    func item(_ id: String) async throws -> Pluggy.Item {
        do { return try await get("/items/\(Self.safe(id))") } catch Failure.server(let code) where [400, 404].contains(code) {
            throw Failure.item(id)
        }
    }

    func accounts(item: String) async throws -> [Pluggy.Account] {
        let page: Pluggy.Page<Pluggy.Account> = try await get("/accounts?itemId=\(Self.safe(item))")
        return page.results
    }

    func transactions(account: String, from day: Day) async throws -> [Pluggy.Tx] {
        var out: [Pluggy.Tx] = []
        var query: String? = "?accountId=\(Self.safe(account))&dateFrom=\(day.iso)"
        // Cada página traz até 500. Quarenta páginas cobrem anos de extrato.
        for _ in 0..<40 {
            guard let q = query else { break }
            let page: Pluggy.Page<Pluggy.Tx> = try await get("/v2/transactions" + q)
            out += page.results
            query = page.next.map { $0.hasPrefix("?") ? $0 : "?" + $0 }
        }
        return out
    }

    private static func safe(_ s: String) -> String { s.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }

    private func login() async throws -> String {
        if let apiKey { return apiKey }
        var r = URLRequest(url: URL(string: Self.root + "/auth")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONEncoder().encode(["clientId": keys.clientId, "clientSecret": keys.clientSecret])
        let (data, code) = try await send(r)
        guard (200..<300).contains(code) else { throw [400, 401, 403].contains(code) ? Failure.keys : Failure.server(code) }
        guard let auth = try? JSONDecoder().decode(Pluggy.Auth.self, from: data) else { throw Failure.format }
        apiKey = auth.apiKey
        return auth.apiKey
    }

    private func get<T: Decodable>(_ path: String, retry: Bool = true) async throws -> T {
        guard let url = URL(string: Self.root + path) else { throw Failure.format }
        var r = URLRequest(url: url)
        r.setValue(try await login(), forHTTPHeaderField: "X-API-KEY")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, code) = try await send(r)
        if retry, code == 401 || code == 403 {
            apiKey = nil
            return try await get(path, retry: false)
        }
        guard (200..<300).contains(code) else { throw Failure.server(code) }
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw Failure.format }
    }

    private func send(_ r: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: r)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch is URLError {
            throw Failure.offline
        }
    }
}
