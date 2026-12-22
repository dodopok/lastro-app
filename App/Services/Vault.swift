import Foundation
import LastroKit
import Security

/// A última leitura do servidor, protegida pelo iPhone, para o app abrir sem internet.
actor Vault {
    static let shared = Vault()

    enum Loaded {
        case fresh
        case reading(Snapshot)
        /// O arquivo existe, mas não deu para ler agora: o iPhone ainda não foi desbloqueado.
        case locked
    }

    static var folder: URL { URL.applicationSupportDirectory.appending(path: "Lastro", directoryHint: .isDirectory) }
    private static var file: URL { folder.appending(path: "leitura.json") }
    /// Até a build 7 os dados moravam aqui.
    private static var oldFile: URL { folder.appending(path: "dados.json") }

    private var written = 0

    static func load() -> Loaded {
        let files = FileManager.default
        if files.fileExists(atPath: file.path) {
            guard let raw = try? Data(contentsOf: file) else { return .locked }
            // Não abriu: o servidor manda outra.
            return (try? Snapshot.decode(raw)).map { .reading($0) } ?? .fresh
        }
        if files.fileExists(atPath: oldFile.path), (try? Data(contentsOf: oldFile)) == nil { return .locked }
        return .fresh
    }

    static func old() -> AppData? { (try? Data(contentsOf: oldFile)).flatMap { try? AppData.decode($0) } }
    static func deleteOld() { try? FileManager.default.removeItem(at: oldFile) }

    /// Gravações podem chegar fora de ordem. Vale a de número maior.
    func save(_ raw: Data, version: Int) throws {
        guard version > written else { return }
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try raw.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        written = version
    }

    func erase(version: Int) {
        guard version > written else { return }
        written = version
        try? FileManager.default.removeItem(at: Self.file)
    }
}

/// Os códigos do Meu Pluggy. Vão para o servidor e não ficam no iPhone.
struct PluggyKeys: Codable, Equatable, Sendable {
    var clientId: String
    var clientSecret: String
    var items: [String]
}

/// O que fica nas Chaves do iPhone: a entrada no servidor. `pluggy` só existe em quem veio de uma versão antiga.
enum Keychain {
    enum Slot: String { case pluggy = "meu-pluggy", server = "servidor" }

    private static func base(_ slot: Slot) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "dev.dodopok.lastro", kSecAttrAccount as String: slot.rawValue]
    }

    private static func get<T: Decodable>(_ slot: Slot, _ type: T.Type) -> T? {
        var q = base(slot)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }

    @discardableResult
    static func write<T: Encodable>(_ value: T, _ slot: Slot = .pluggy) -> Bool {
        guard let d = try? JSONEncoder().encode(value) else { return false }
        delete(slot)
        var q = base(slot)
        q[kSecValueData as String] = d
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func read() -> PluggyKeys? { get(.pluggy, PluggyKeys.self) }
    static func server() -> ServerKey? { get(.server, ServerKey.self) }
    static func delete(_ slot: Slot = .pluggy) { SecItemDelete(base(slot) as CFDictionary) }
}
