import LastroKit
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Lock.self) private var lock
    @Environment(\.scenePhase) private var phase
    @Namespace private var zoom
    @State private var incoming: IncomingFile?

    private var mustLock: Bool { store.data.settings.lock && store.data.settings.onboarded && !store.frozen }

    var body: some View {
        ZStack {
            if store.data.settings.onboarded {
                Tabs().transition(.opacity)
            } else {
                Onboarding().transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.45), value: store.data.settings.onboarded)
        .environment(\.zoom, zoom)
        .fullScreenCover(item: Bindable(router).cover) { c in
            Group {
                switch c {
                case .conferir: ReviewScreen()
                case .preparar: PlanScreen()
                }
            }
            .host()
            .navigationTransition(.zoom(sourceID: c.rawValue, in: zoom))
        }
        .overlay {
            if mustLock, !lock.open || phase != .active { LockCover().transition(.opacity) }
        }
        .task(id: phase == .active && mustLock) { if phase == .active, mustLock { await lock.ask() } }
        .onOpenURL { url in
            do { incoming = IncomingFile(content: try AppStore.read(url)) } catch { store.say(error.localizedDescription) }
        }
        .incoming($incoming)
        #if DEBUG
        .task { DebugStart.apply(router, store) }
        #endif
    }
}

private struct Tabs: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Hoje", systemImage: "sun.max", value: AppTab.hoje) {
                NavigationStack(path: $router.hoje) { TodayScreen().routes() }
            }
            .badge(store.engine.questions.count)
            Tab("Extrato", systemImage: "list.bullet", value: AppTab.extrato) {
                NavigationStack(path: $router.extrato) { StatementScreen().routes() }
            }
            Tab("Contas", systemImage: "calendar.badge.checkmark", value: AppTab.contas) {
                NavigationStack(path: $router.contas) { BillsScreen().routes() }
            }
            Tab("Mês", systemImage: "chart.bar", value: AppTab.mes) {
                NavigationStack(path: $router.mes) { MonthScreen().routes() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .host(toastBottom: 92)
        .sensoryFeedback(.selection, trigger: router.tab)
    }
}

extension View {
    fileprivate func routes() -> some View {
        navigationDestination(for: Route.self) { r in
            switch r {
            case .conselhos: AdviceScreen()
            case .comprar: CanBuyScreen()
            case .entradas: IncomesScreen()
            case .parceiro: PartnerScreen()
            case .cartoes: CardsScreen()
            case .cartao(let id): CardScreen(id: id)
            case .divida(let id): DebtScreen(id: id)
            case .limites: LimitsScreen()
            case .ajustes: SettingsScreen()
            case .avisos: NoticesScreen()
            case .bancos: BanksScreen()
            case .conectar: ConnectScreen()
            case .web: WebScreen()
            }
        }
    }
}

private struct LockCover: View {
    @Environment(Lock.self) private var lock
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ZStack {
            Tone.petrol.ignoresSafeArea()
            VStack(spacing: 28) {
                BalanceStrip(values: [62, 50, 40, 27, 15].map { Money(cents: $0) }, days: 5, height: 96, grow: false).frame(width: 120)
                if phase == .active, lock.refused {
                    Button("Abrir com Face ID") { Task { await lock.unlock() } }
                        .buttonStyle(.big(.white, height: 50)).frame(width: 220)
                }
            }
        }
    }
}

// MARK: - Arquivos que chegam

struct IncomingFile: Identifiable {
    let id = UUID()
    var content: AppStore.Incoming
}

/// Pergunta de onde é o arquivo antes de juntar aos dados.
private struct IncomingFlow: ViewModifier {
    @Binding var file: IncomingFile?
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content.confirmationDialog(title, isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }), titleVisibility: .visible,
                                   presenting: file) { f in
            switch f.content {
            case .lastro(let d):
                Button(store.data.settings.onboarded && !store.isDemo ? "Trocar tudo por este arquivo" : "Usar este arquivo", role: store.data.settings.onboarded && !store.isDemo ? .destructive : nil) {
                    store.replace(with: d)
                }
            case .statement(let e, let balance, _):
                Button("Minha conta") { store.add(e, balance: balance, cardId: nil) }
                ForEach(store.data.cards) { c in Button("Cartão \(c.name)") { store.add(e, balance: nil, cardId: c.id) } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { f in
            switch f.content {
            case .lastro(let d): Text("São \(d.transactions.count) lançamentos, \(d.bills.count) contas e \(d.incomes.count) entradas. O que está no app agora sai.")
            case .statement(let e, _, _): Text("Achei \(e.count) lançamentos. O que já existe não entra de novo.")
            }
        }
    }

    private var title: String {
        if case .statement(_, _, let name)? = file?.content { return "De onde é \(name)?" }
        return "Arquivo do Lastro"
    }
}

extension View {
    func incoming(_ file: Binding<IncomingFile?>) -> some View { modifier(IncomingFlow(file: file)) }

    /// Escolhe um arquivo e abre a pergunta acima.
    func importer(_ shown: Binding<Bool>, into file: Binding<IncomingFile?>, store: AppStore) -> some View {
        fileImporter(isPresented: shown, allowedContentTypes: [.json, .commaSeparatedText, .plainText, .data]) { r in
            guard case .success(let url) = r else { return }
            do { file.wrappedValue = IncomingFile(content: try AppStore.read(url)) } catch { store.say(error.localizedDescription) }
        }
    }
}

#if DEBUG
/// `-tela conferir` abre direto numa tela, para as fotos.
enum DebugStart {
    @MainActor
    static func apply(_ router: Router, _ store: AppStore) {
        let a = ProcessInfo.processInfo.arguments
        guard store.frozen, let i = a.firstIndex(of: "-tela"), a.indices.contains(i + 1) else { return }
        switch a[i + 1] {
        case "extrato": router.tab = .extrato
        case "contas": router.tab = .contas
        case "mes": router.tab = .mes
        case "mes-que-vem": router.showMonth(store.engine.next.key)
        case "conferir": router.cover = .conferir
        case "preparar": router.cover = .preparar
        case "conselhos": router.go(.conselhos)
        case "comprar": router.go(.comprar)
        case "entradas": router.go(.entradas)
        case "parceiro": router.go(.parceiro)
        case "cartoes": router.go(.cartoes)
        case "cartao": router.go(.cartao(store.data.cards.first?.id ?? ""))
        case "limites": router.go(.limites)
        case "ajustes": router.go(.ajustes)
        case "avisos": router.go(.avisos)
        case "bancos": router.go(.bancos)
        case "conectar": router.go(.conectar)
        case "web": router.go(.web)
        default: break
        }
    }
}
#endif
