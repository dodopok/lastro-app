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
            if store.waiting {
                Waiting().transition(.opacity)
            } else if store.data.settings.onboarded {
                Tabs().transition(.opacity)
            } else {
                Onboarding().transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.45), value: store.data.settings.onboarded)
        .animation(.smooth(duration: 0.45), value: store.waiting)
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
        .onOpenURL { store.open($0, into: $incoming) }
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
            case .pagar: PayScreen()
            case .assinaturas: SubscriptionsScreen()
            case .fontes: SourcesScreen()
            }
        }
    }
}

/// Já entrou, e a primeira leitura ainda está vindo.
private struct Waiting: View {
    @Environment(AppStore.self) private var store
    @State private var entering = false

    var body: some View {
        ZStack {
            Tone.petrol.ignoresSafeArea()
            VStack(spacing: 20) {
                BalanceStrip(values: [62, 50, 40, 27, 15].map { Money(cents: $0) }, days: 5, height: 96, grow: false).frame(width: 120)
                Text(store.serverError == nil ? "Buscando suas contas…" : "Não consegui buscar suas contas").font(.display(22)).foregroundStyle(.white)
                if let problem = store.serverError {
                    Text(problem).font(.body(16)).foregroundStyle(Tone.onDark)
                    if store.signedOut {
                        Button("Entrar de novo") { entering = true }.buttonStyle(.big(.white, height: 50))
                    } else {
                        Button("Tentar de novo") { Task { await store.refresh() } }.buttonStyle(.big(.white, height: 50))
                    }
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 40)
        }
        .sheet(isPresented: $entering) { WebEntry(address: store.server?.address ?? "") { entering = false }.presentationDetents([.large]) }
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

extension AppStore {
    /// O servidor diz o que há no arquivo, e aí a tela pergunta o que fazer.
    func open(_ url: URL, into file: Binding<IncomingFile?>) {
        say("Lendo o arquivo…")
        Task {
            do { file.wrappedValue = IncomingFile(content: try await look(at: url)) } catch { say(error.localizedDescription) }
        }
    }
}

/// Pergunta de onde é o arquivo antes de juntar aos dados.
private struct IncomingFlow: ViewModifier {
    @Binding var file: IncomingFile?
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content.confirmationDialog(title, isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }), titleVisibility: .visible,
                                   presenting: file) { f in
            switch f.content.content.kind {
            case .lastro:
                Button(store.data.settings.onboarded ? "Trocar tudo por este arquivo" : "Usar este arquivo", role: store.data.settings.onboarded ? .destructive : nil) {
                    Task { await store.replace(with: f.content) }
                }
            case .extrato:
                Button("Minha conta") { Task { await store.add(f.content, cardId: nil) } }
                ForEach(store.data.cards) { c in Button("Cartão \(c.name)") { Task { await store.add(f.content, cardId: c.id) } } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { f in
            let c = f.content.content
            switch c.kind {
            case .lastro: Text("São \(c.transactions) lançamentos, \(c.bills ?? 0) contas e \(c.incomes ?? 0) entradas. O que está no app e na web agora sai.")
            case .extrato: Text("Achei \(c.transactions) lançamentos. O que já existe não entra de novo.")
            }
        }
    }

    private var title: String {
        guard let f = file?.content, f.content.kind == .extrato else { return "Arquivo do Lastro" }
        return "De onde é \(f.name)?"
    }
}

extension View {
    func incoming(_ file: Binding<IncomingFile?>) -> some View { modifier(IncomingFlow(file: file)) }

    /// Escolhe um arquivo e abre a pergunta acima.
    func importer(_ shown: Binding<Bool>, into file: Binding<IncomingFile?>, store: AppStore) -> some View {
        fileImporter(isPresented: shown, allowedContentTypes: [.json, .commaSeparatedText, .plainText, .data]) { r in
            guard case .success(let url) = r else { return }
            store.open(url, into: file)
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
        case "pagar": router.go(.pagar)
        case "assinaturas": router.go(.assinaturas)
        case "fontes": router.go(.fontes)
        default: break
        }
    }
}
#endif
