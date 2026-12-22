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
        try await keep(PendingNotice(title: titulo, text: texto))
        return .result()
    }
}

/// Para a automação da Carteira: compra por aproximação com um cartão deste iPhone.
struct AnotarCompraIntent: AppIntent {
    static let title: LocalizedStringResource = "Anotar compra da Carteira"
    static let description = IntentDescription("Anota no Lastro uma compra feita por aproximação.")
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
        if try await keep(PendingNotice(amount: valor, shop: loja, card: cartao)) == .refused { throw IntentProblem.amount }
        return .result()
    }
}

/// Primeiro guarda no aparelho, depois manda. Sem internet o atalho termina bem, e o aviso vai na próxima vez.
@MainActor
@discardableResult
private func keep(_ n: PendingNotice) async throws -> AppStore.Delivery {
    do { return try await AppStore.shared.note(n) } catch { throw IntentProblem.locked }
}

struct QuantoPossoGastarIntent: AppIntent {
    static let title: LocalizedStringResource = "Quanto posso gastar hoje"
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppStore.shared
        guard store.reloadIfLocked() else { throw IntentProblem.locked }
        await store.refresh()
        guard store.hasReading else { throw IntentProblem.empty }
        let value = BRL.format(store.engine.safe.perDay)
        if store.isStale { return .result(dialog: "Sem internet agora. Na última leitura, de \(store.engine.today.long), dava pra gastar \(value) por dia.") }
        return .result(dialog: "Hoje dá pra gastar \(value).")
    }
}

enum IntentProblem: Error, CustomLocalizedStringResourceConvertible {
    case locked, amount, empty
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .locked: "Não consegui guardar. Desbloqueie o aparelho uma vez e tente de novo."
        case .empty: "Abra o Lastro e entre nos seus dados primeiro."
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
