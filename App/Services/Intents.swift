import AppIntents
import LastroKit

/// O Atalhos chama isto a cada aviso do app do banco. Roda com o app fechado.
struct AnotarAvisoIntent: AppIntent {
    static let title: LocalizedStringResource = "Anotar aviso do banco"
    static let description = IntentDescription("Lê o texto de um aviso do banco e anota a compra ou o Pix no Lastro.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Texto do aviso")
    var texto: String
    @Parameter(title: "Título do aviso")
    var titulo: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Anotar \(\.$texto) no Lastro") { \.$titulo }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = AppStore.shared
        guard store.reloadIfLocked() else { throw IntentProblem.locked }
        // Alguns bancos dizem "Compra aprovada" só no título.
        store.register(notice: [titulo, texto].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ": "))
        await store.flush()
        return .result()
    }
}

/// Para a automação da Carteira: compra por aproximação com um cartão deste iPhone.
struct AnotarCompraIntent: AppIntent {
    static let title: LocalizedStringResource = "Anotar compra da Carteira"
    static let description = IntentDescription("Anota no Lastro uma compra feita por aproximação com o iPhone.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Valor")
    var valor: String
    @Parameter(title: "Loja")
    var loja: String
    @Parameter(title: "Cartão")
    var cartao: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Anotar \(\.$valor) em \(\.$loja)") { \.$cartao }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = AppStore.shared
        guard store.reloadIfLocked() else { throw IntentProblem.locked }
        guard let m = BRL.parseLoose(valor), m.cents > 0 else { throw IntentProblem.amount }
        store.register(applePay: m, merchant: loja, card: cartao)
        await store.flush()
        return .result()
    }
}

struct QuantoPossoGastarIntent: AppIntent {
    static let title: LocalizedStringResource = "Quanto posso gastar hoje"
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppStore.shared
        guard store.reloadIfLocked() else { throw IntentProblem.locked }
        store.wake()
        return .result(dialog: "Hoje dá pra gastar \(BRL.format(store.engine.safe.perDay)).")
    }
}

enum IntentProblem: Error, CustomLocalizedStringResourceConvertible {
    case locked, amount
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .locked: "Desbloqueie o iPhone uma vez para o Lastro anotar."
        case .amount: "Não entendi o valor da compra."
        }
    }
}

struct LastroShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: QuantoPossoGastarIntent(), phrases: ["Quanto posso gastar hoje no \(.applicationName)"],
                    shortTitle: "Quanto posso gastar", systemImageName: "wallet.bifold")
    }
}
