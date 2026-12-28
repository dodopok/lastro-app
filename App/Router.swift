import LastroKit
import Observation
import SwiftUI

enum AppTab: Hashable { case hoje, extrato, contas, mes }

enum Route: Hashable {
    case conselhos, comprar, entradas, parceiro, cartoes, limites, ajustes, avisos, bancos, conectar, web, pagar, assinaturas, fontes
    case cartao(String)
    case divida(String)
}

enum Cover: String, Identifiable {
    case conferir, preparar
    var id: String { rawValue }
}

enum Sheet: Identifiable, Hashable {
    case lancamento(String)
    case conta(String?)
    case entrada(String?)
    /// Entrada nova já preenchida.
    case novaEntrada(Income)
    case compra(billId: String, itemId: String?)
    case colarCompras(String)
    case cartao(String?)
    case parceiro
    case dinheiro
    case recebi
    /// O Pix de uma conta.
    case pix(String)
    /// As assinaturas de um dia do calendário.
    case assinatura(ids: [String], day: Day?)
    case novaAssinatura

    var id: Self { self }
}

enum StatementFilter: Hashable {
    case tudo, diaADia, contas, entradas
    case categoria(Cat)
}

@MainActor
@Observable
final class Router {
    var tab: AppTab = .hoje
    var cover: Cover?
    var filter: StatementFilter = .tudo
    /// Chave do mês aberto no Extrato e no Mês. Vazio é o atual.
    var statementCycle: String?
    var monthCycle: String?
    var hoje: [Route] = []
    var extrato: [Route] = []
    var contas: [Route] = []
    var mes: [Route] = []

    /// A tela de pagar já está aberta nesta aba.
    var showsPay: Bool {
        switch tab {
        case .hoje: hoje.last == .pagar
        case .extrato: extrato.last == .pagar
        case .contas: contas.last == .pagar
        case .mes: mes.last == .pagar
        }
    }

    func go(_ r: Route) {
        cover = nil
        switch tab {
        case .hoje: hoje.append(r)
        case .extrato: extrato.append(r)
        case .contas: contas.append(r)
        case .mes: mes.append(r)
        }
    }

    func show(_ f: StatementFilter, cycle: String? = nil) {
        filter = f
        statementCycle = cycle
        extrato = []
        tab = .extrato
    }

    func showMonth(_ key: String?) {
        monthCycle = key
        mes = []
        cover = nil
        tab = .mes
    }

    func home() {
        cover = nil
        hoje = []
        tab = .hoje
    }
}

// MARK: - Folhas

private struct OpenSheetKey: EnvironmentKey {
    static let defaultValue = OpenSheet { _ in }
}

struct OpenSheet: @unchecked Sendable {
    var open: @MainActor (Sheet) -> Void
    init(_ open: @escaping @MainActor (Sheet) -> Void) { self.open = open }
    @MainActor func callAsFunction(_ s: Sheet) { open(s) }
}

private struct ZoomKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// Abre uma folha por cima da tela em que a pessoa está.
    var openSheet: OpenSheet {
        get { self[OpenSheetKey.self] }
        set { self[OpenSheetKey.self] = newValue }
    }
    var zoom: Namespace.ID? {
        get { self[ZoomKey.self] }
        set { self[ZoomKey.self] = newValue }
    }
}

/// Dá a uma tela cheia as folhas e o aviso com Desfazer.
struct Host: ViewModifier {
    @State private var sheet: Sheet?
    var toastBottom: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .environment(\.openSheet, OpenSheet { sheet = $0 })
            .overlay(alignment: .bottom) { ToastView().padding(.bottom, toastBottom) }
            .sheet(item: $sheet) { s in
                switch s {
                case .lancamento(let id): TransactionSheet(id: id)
                case .conta(let id): BillSheet(id: id)
                case .entrada(let id): IncomeSheet(id: id)
                case .novaEntrada(let i): IncomeSheet(draft: i)
                case .compra(let bill, let item): ItemSheet(billId: bill, itemId: item)
                case .colarCompras(let id): PasteItemsSheet(billId: id)
                case .cartao(let id): CardSheet(id: id)
                case .parceiro: PartnerSheet()
                case .dinheiro: CashSheet()
                case .recebi: ReceivedSheet()
                case .pix(let id): PixSheet(id: id)
                case .assinatura(let ids, let day): SubscriptionSheet(ids: ids, day: day)
                case .novaAssinatura: NewSubscriptionSheet()
                }
            }
    }
}

extension View {
    func host(toastBottom: CGFloat = 24) -> some View { modifier(Host(toastBottom: toastBottom)) }

    @ViewBuilder
    func zoomSource(_ id: String, in ns: Namespace.ID?) -> some View {
        if let ns { matchedTransitionSource(id: id, in: ns) } else { self }
    }
}

struct ToastView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ZStack {
            if let t = store.toast {
                HStack(spacing: 12) {
                    Text(t.text).font(.body(15, .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                    if t.canUndo {
                        Button("Desfazer") { store.undo() }
                            .font(.body(15, .bold)).foregroundStyle(Tone.orangeSoft).frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, t.canUndo ? 4 : 14)
                .background(Tone.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: Tone.ink.opacity(0.25), radius: 14, y: 6)
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(t.id)
                .onAppear { AccessibilityNotification.Announcement(t.text).post() }
            }
        }
        .sensoryFeedback(trigger: store.toast) { _, new in new == nil ? nil : .success }
    }
}
