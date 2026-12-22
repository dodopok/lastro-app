import LastroKit
import SwiftUI

/// O servidor onde os dados moram. O app e a web mostram as mesmas contas.
struct WebScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var leaving = false
    @State private var again = false

    var body: some View {
        Page("Versão web") {
            if let server = store.server, !again {
                Lead("O que você muda num lugar aparece no outro.")
                Block("Onde está", top: 24) {
                    Row {
                        IconTile(symbol: "laptopcomputer.and.iphone")
                        TwoLines(title: server.host, sub: store.serverError ?? "Ligada", subColor: store.serverError == nil ? Tone.green : Tone.red)
                    }
                    NavRow(title: "Abrir no navegador", sub: "Entre com a mesma senha", symbol: "safari") { if let u = URL(string: server.address) { openURL(u) } }
                }
                Block(top: 20) {
                    if store.serverError != nil {
                        Button("Entrar de novo") { withAnimation(Motion.card) { again = true } }.buttonStyle(.big(height: 50)).padding(.bottom, 10)
                    }
                    Button("Sair deste iPhone") { leaving = true }.buttonStyle(.big(.danger, height: 48))
                }
            } else {
                Lead("Seus dados e as contas moram na versão web. Entre com o endereço e a senha que você criou lá.")
                WebForm(address: store.server?.address ?? "") {
                    withAnimation(Motion.card) { again = false }
                    store.say("Versão web ligada")
                }
                .padding(.horizontal, 20).padding(.top, 24)
            }
        }
        .confirmationDialog("Sair deste iPhone?", isPresented: $leaving, titleVisibility: .visible) {
            Button("Sair", role: .destructive) {
                router.home()
                store.leaveServer()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(store.leavingText)
        }
    }
}

extension AppStore {
    var leavingText: String {
        let n = pendingNotices.count
        return "A última leitura sai deste iPhone. Tudo continua na web, e você pode entrar de novo quando quiser."
            + (n == 0 ? "" : " \(n == 1 ? "1 aviso do banco ainda não foi mandado e fica guardado" : "\(n) avisos do banco ainda não foram mandados e ficam guardados") aqui até você entrar.")
    }
}

/// A mesma entrada, por cima da tela de boas-vindas.
struct WebEntry: View {
    var address: String
    var done: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Entrar na versão web").font(.display(28)).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
                Text("Seus dados moram na versão web. Entre com o endereço e a senha que você criou lá.").font(.body(17)).foregroundStyle(Tone.soft)
                WebForm(address: address, done: done).padding(.top, 14)
                Button("Agora não") { dismiss() }.buttonStyle(.big(.plain, height: 48))
            }
            .padding(.horizontal, 20)
            .padding(.top, 32)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { Tone.ground.ignoresSafeArea() }
    }
}

struct WebForm: View {
    @State var address: String
    var done: () -> Void
    @Environment(AppStore.self) private var store
    @State private var password = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var choice: Choice?

    private struct Choice: Identifiable {
        let id = UUID()
        var web: Int
        var mine: Int
        var key: ServerKey
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Field(label: "Endereço", text: $address, prompt: "https://…", keyboard: .URL, mono: true)
            Field(label: "Senha", text: $password, prompt: "A da versão web", mono: true, secret: true)
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.body(15, .semibold)).foregroundStyle(Tone.red).transition(.opacity)
            }
            Button { enter() } label: {
                HStack(spacing: 10) {
                    if busy { ProgressView().tint(.white) }
                    Text(busy ? "Entrando…" : "Entrar")
                }
            }
            .buttonStyle(.big())
            .disabled(address.isEmpty || password.isEmpty || busy)
            Text("A senha não fica guardada. O iPhone guarda nas Chaves só a entrada deste aparelho, que você pode cortar pela web.")
                .font(.body(14)).foregroundStyle(Tone.muted).lineSpacing(3)
        }
        .sensoryFeedback(.error, trigger: problem) { $1 != nil }
        .confirmationDialog("Qual dos dois vale?", isPresented: Binding(get: { choice != nil }, set: { if !$0 { choice = nil } }), titleVisibility: .visible, presenting: choice) { c in
            Button("Usar os dados da web") { run { try await store.take(c.key) } }
            Button("Usar os deste iPhone", role: .destructive) { run { try await store.sendMine(c.key) } }
            Button("Cancelar", role: .cancel) { store.giveUp(c.key) }
        } message: { c in
            Text("A web tem \(c.web) lançamentos e este iPhone tem \(c.mine). O outro lado é trocado.")
        }
    }

    private func enter() {
        busy = true
        withAnimation { problem = nil }
        Task {
            defer { busy = false }
            do {
                switch try await store.enterServer(address, password: password) {
                case .done: finish()
                case .choose(let web, let mine, let key): choice = Choice(web: web, mine: mine, key: key)
                }
            } catch { withAnimation { problem = error.localizedDescription } }
        }
    }

    private func run(_ body: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await body()
                finish()
            } catch { withAnimation { problem = error.localizedDescription } }
        }
    }

    private func finish() {
        password = ""
        done()
    }
}
