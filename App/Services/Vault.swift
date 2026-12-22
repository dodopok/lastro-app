import Foundation
import LastroKit
import Security

/// O arquivo com tudo que o app sabe, protegido pelo iPhone. Com a versão web ligada, há uma cópia no servidor.
actor Vault {
    static let shared = Vault()

    enum Loaded {
        case fresh
        case data(AppData)
        /// O arquivo existe, mas não deu para ler agora. Nada pode ser gravado por cima.
        case locked
    }

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Lastro", directoryHint: .isDirectory)
    }
    private static var file: URL { folder.appending(path: "dados.json") }

    private var written = 0

    static func load() -> Loaded {
        guard FileManager.default.fileExists(atPath: file.path) else { return .fresh }
        guard let raw = try? Data(contentsOf: file) else { return .locked }
        if let d = try? AppData.decode(raw) { return .data(d) }
        // Arquivo estragado: guarda uma cópia antes de recomeçar.
        let copy = folder.appending(path: "dados-com-erro-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: file, to: copy)
        return .fresh
    }

    /// Gravações podem chegar fora de ordem. Vale a de número maior.
    func save(_ data: AppData, version: Int) throws {
        guard version > written else { return }
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try data.encoded().write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        written = version
    }
}

/// Os códigos do Meu Pluggy, guardados nas Chaves do iPhone.
struct PluggyKeys: Codable, Equatable, Sendable {
    var clientId: String
    var clientSecret: String
    var items: [String]
}

/// O que fica nas Chaves do iPhone: os códigos do Meu Pluggy e a entrada na versão web.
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
