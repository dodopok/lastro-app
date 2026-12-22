import Foundation

/// Um aviso do banco ou uma compra da Carteira, do jeito que chegou no iPhone.
public struct PendingNotice: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    /// Quando chegou aqui. Vale para o dia do gasto, mesmo que ele só saia do iPhone amanhã.
    public var quando: Date
    public var titulo: String?
    public var texto: String?
    public var valor: String?
    public var loja: String?
    public var cartao: String?

    public init(title: String?, text: String, at: Date = Date()) {
        id = UUID().uuidString
        quando = at
        titulo = title
        texto = text
    }

    public init(amount: String, shop: String, card: String?, at: Date = Date()) {
        id = UUID().uuidString
        quando = at
        valor = amount
        loja = shop
        cartao = card
    }
}

/// Os avisos que ainda não chegaram ao servidor. Cada um é um arquivo, gravado antes de tentar mandar, e só sai quando o servidor confirma.
public struct NoticeBox: Sendable {
    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    private func file(_ id: String) -> URL { folder.appendingPathComponent("\(id).json") }

    public func put(_ n: PendingNotice) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if canImport(Darwin)
        try JSON.encoder.encode(n).write(to: file(n.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSON.encoder.encode(n).write(to: file(n.id), options: .atomic)
        #endif
    }

    /// Do mais velho para o mais novo. Um arquivo que não abre agora fica onde está.
    public var waiting: [PendingNotice] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSON.decoder.decode(PendingNotice.self, from: Data(contentsOf: $0)) }
            .sorted { ($0.quando, $0.id) < ($1.quando, $1.id) }
    }

    public func remove(_ id: String) { try? FileManager.default.removeItem(at: file(id)) }
}
