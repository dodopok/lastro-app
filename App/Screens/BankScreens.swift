import LastroKit
import SwiftUI

// MARK: - Gastos na hora

struct NoticesScreen: View {
    var body: some View {
        Page("Gastos na hora") {
            Lead("O banco avisa no iPhone e o Lastro anota em segundos. É de graça.")
            NoticeGuide().padding(.horizontal, 20).padding(.top, 20)
            NoticesWaiting()
            NoticeHistory()
            Block("Se um aviso falhar", note: "Uma vez por dia o Meu Pluggy confere tudo. Ele completa o que faltou e não repete o que já entrou.") { EmptyView() }
        }
    }
}

/// O passo a passo do atalho, usado também no começo do app.
struct NoticeGuide: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var test = "Compra aprovada no débito: R$ 72,57 em IFD*CANTINA DA PRACA"
    @State private var tested: NoticeAnswer.Notice?
    @State private var testing = false
    @State private var showCard = false

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            demo
            NumberedStep(number: 1, title: "Ligue os avisos do banco") {
                Text("No app do banco, ative os avisos de compra no débito e de Pix.")
            }
            NumberedStep(number: 2, title: "Crie a automação") {
                VStack(alignment: .leading, spacing: 6) {
                    line("No Atalhos, toque em Automação e no +.")
                    line("Escolha **Notificação** e o app do seu banco.")
                    line("Marque **Executar Imediatamente**.")
                    line("Adicione a ação **Anotar aviso do banco**, do Lastro.")
                    line("Em Texto do aviso, escolha **Entrada do Atalho** e toque nela pra pegar o **corpo** da notificação.")
                    line("Em Título do aviso, faça igual com o **título**.")
                }
                Button("Abrir o Atalhos") { if let u = URL(string: "shortcuts://create-automation") { openURL(u) } }
                    .buttonStyle(.big(height: 50)).padding(.top, 6)
                Text("O gatilho Notificação existe a partir do iOS 27.").font(.body(14)).foregroundStyle(Tone.muted)
            }
            NumberedStep(number: 3, title: "Compras por aproximação") {
                Text("Se os cartões estão na Carteira deste iPhone, dá pra pegar a compra na hora também.")
                DisclosureGroup("Ver como", isExpanded: $showCard) {
                    VStack(alignment: .leading, spacing: 6) {
                        line("Nova automação com o gatilho **Carteira**.")
                        line("Marque os cartões e **Executar Imediatamente**.")
                        line("Adicione **Anotar compra da Carteira**, do Lastro.")
                        line("Preencha Valor, Loja e Cartão com os campos da transação.")
                    }
                    .padding(.top, 8)
                }
                .font(.body(15, .semibold)).tint(Tone.green)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Testar com um aviso").font(.display(18, bold: true)).foregroundStyle(Tone.ink)
                Text("Cole um aviso do seu banco e veja o que eu entendo. Nada é gravado.").font(.body(15)).foregroundStyle(Tone.soft)
                Field(label: "Texto do aviso", text: $test, mono: true)
                Button("Testar", action: tryOut).buttonStyle(.big(.quiet, height: 50)).disabled(testing)
            }
        }
    }

    private func tryOut() {
        testing = true
        Task {
            defer { testing = false }
            do {
                let n = try await store.read(notice: test)
                withAnimation(Motion.card) { tested = n }
                if n == nil { store.say("Não achei uma compra nem um Pix nesse texto") }
            } catch { store.say(error.localizedDescription) }
        }
    }

    private func line(_ t: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
            Text(t)
        }
        .font(.body(15)).foregroundStyle(Tone.soft)
    }

    private var demo: some View {
        let n = tested, cat = n?.category ?? .delivery
        return VStack(alignment: .leading, spacing: 0) {
            Text(n == nil ? "Exemplo de aviso do banco" : "Eu li assim").font(.body(14)).foregroundStyle(Tone.onDark)
            Text(n == nil ? "Compra de R$ 72,57 no débito, iFood" : test).font(.body(16, .semibold)).foregroundStyle(.white).padding(.top, 4).padding(.bottom, 14)
            Rectangle().fill(Tone.darkLine).frame(height: 1)
            HStack(spacing: 12) {
                IconTile(symbol: cat.symbol, dark: true).contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(n.map { $0.title.isEmpty ? "Sem nome" : $0.title } ?? "iFood").font(.body(16, .semibold))
                    Text("Anotado em \(store.name(cat))").font(.body(14)).foregroundStyle(Tone.onDark)
                }
                Spacer()
                Text(BRL.format(n?.amount ?? Money(cents: 7257))).font(.body(16, .bold)).monospacedDigit().contentTransition(.numericText())
            }
            .foregroundStyle(.white)
            .padding(.top, 14)
        }
        .padding(18)
        .background(Tone.petrol, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .sensoryFeedback(.success, trigger: tested) { $1 != nil }
        .accessibilityElement(children: .combine)
    }
}

/// Avisos que chegaram sem internet. Vão sozinhos quando ela volta.
private struct NoticesWaiting: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let list = store.pendingNotices
        if !list.isEmpty {
            Block("Esperando a internet", note: "Estão guardados neste iPhone e vão sozinhos, com a hora em que chegaram.") {
                ForEach(list.suffix(8)) { n in
                    Row {
                        Image(systemName: "clock").font(.system(size: 20)).foregroundStyle(Tone.muted).frame(width: 28)
                        TwoLines(title: n.texto ?? [n.valor, n.loja].compactMap { $0 }.joined(separator: " em "),
                                 sub: n.quando.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "pt_BR"))))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct NoticeHistory: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if !store.data.notices.isEmpty {
            Block("Últimos avisos") {
                ForEach(store.data.notices.prefix(8)) { n in
                    Row {
                        Image(systemName: icon(n.outcome)).font(.system(size: 20)).foregroundStyle(n.outcome == .ignorado ? Tone.muted : Tone.petrol).frame(width: 28)
                        TwoLines(title: n.text, sub: sub(n))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func icon(_ o: NoticeLog.Outcome) -> String {
        switch o {
        case .anotado: "checkmark.circle.fill"
        case .repetido: "equal.circle"
        case .ignorado: "minus.circle"
        }
    }

    private func sub(_ n: NoticeLog) -> String {
        let when = n.at.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "pt_BR")))
        return switch n.outcome {
        case .anotado: "Anotado, \(when)"
        case .repetido: "Já estava aqui, \(when)"
        case .ignorado: "Não era gasto, \(when)"
        }
    }
}

// MARK: - Bancos e regras

struct BanksScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var leaving = false

    var body: some View {
        let d = store.data
        Page("Bancos e regras") {
            Block("Como atualiza", top: 12) {
                NavRow(title: "Na hora", sub: "Avisos do banco no iPhone", symbol: "bolt") { router.go(.avisos) }
                NavRow(title: "Uma vez por dia", sub: store.hasKeys ? last : "Ligue o Meu Pluggy", symbol: "arrow.triangle.2.circlepath") { router.go(.conectar) }
            }
            if store.hasKeys {
                Block(top: 16) {
                    Button { Task { await store.sync(manual: true) } } label: {
                        HStack(spacing: 10) {
                            if store.syncing { ProgressView().tint(Tone.ink) } else { Image(systemName: "arrow.clockwise") }
                            Text(store.syncing ? "Buscando nos bancos…" : "Atualizar agora")
                        }
                    }
                    .buttonStyle(.big(.quiet, height: 50))
                    .disabled(store.syncing)
                    if let e = store.syncError { Text(e).font(.body(14)).foregroundStyle(Tone.red).padding(.top, 10) }
                }
            }
            if !store.engine.unlinkedCards.isEmpty {
                Block("Que cartão é este?", note: "O Meu Pluggy trouxe estes cartões. Diga qual é qual pra eu ler as compras.") {
                    ForEach(store.engine.unlinkedCards) { a in
                        Menu {
                            ForEach(d.cards.filter { $0.accountId == nil }) { c in Button(c.name) { store.link(a, to: c.id) } }
                            Button("É um cartão novo", systemImage: "plus") { store.link(a, to: nil) }
                        } label: {
                            Row {
                                IconTile(symbol: "creditcard")
                                TwoLines(title: a.name, sub: "Toque pra escolher", subColor: Tone.orangeText)
                                Image(systemName: "chevron.up.chevron.down").foregroundStyle(Tone.muted)
                            }
                        }
                    }
                }
            }
            Block("Contas e cartões") {
                ForEach(d.accounts.filter { $0.kind == .conta }) { a in
                    bank(a.name, a.itemId == nil ? "Saldo do arquivo: \(BRL.format(a.balance))" : "Saldo: \(BRL.format(a.balance))", a.itemId != nil)
                }
                ForEach(d.cards) { c in bank(c.name, c.accountId == nil ? "Cartão, sem leitura automática" : "Cartão, lido pelo Meu Pluggy", c.accountId != nil) }
                AddRow(title: store.hasKeys ? "Ligar outro banco" : "Ligar pelo Meu Pluggy") { router.go(.conectar) }
            }
            Block("O que eu aprendi", note: d.rules.isEmpty ? "Quando você marcar \"fazer igual da próxima vez\", a regra aparece aqui." : nil) {
                ForEach(d.rules) { r in
                    Row(minHeight: 56) {
                        Text(r.text).font(.body(16)).foregroundStyle(Tone.ink)
                        Spacer()
                        Button { store.change("Regra esquecida") { $0.rules.removeAll { $0.id == r.id } } } label: {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Tone.muted).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Esquecer a regra: \(r.text)")
                    }
                    .transition(.opacity.combined(with: .move(edge: .leading)))
                }
            }
            if store.hasKeys {
                Block(top: 20) {
                    ForEach(d.items) { i in
                        if let x = i.consentExpiresAt, Day(date: x).year < 2100 {
                            Text("\(i.name): autorização até \(Day(date: x).long) de \(String(Day(date: x).year))").font(.body(14)).foregroundStyle(Tone.muted)
                        }
                    }
                    Button("Desligar o Meu Pluggy") { leaving = true }.buttonStyle(.big(.danger, height: 48))
                }
            }
        }
        .confirmationDialog("Desligar o Meu Pluggy?", isPresented: $leaving, titleVisibility: .visible) {
            Button("Desligar", role: .destructive) { store.disconnect() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Os lançamentos ficam. Só param de chegar novos.") }
    }

    private var last: String {
        guard let l = store.data.settings.lastSync else { return "Ainda não leu nada" }
        return "Lido em " + l.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "pt_BR")))
    }

    private func bank(_ name: String, _ sub: String, _ on: Bool) -> some View {
        Row {
            Text(name.prefix(1)).font(.display(18)).foregroundStyle(Tone.ink).frame(width: 40, height: 40)
                .background(Tone.tile, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).accessibilityHidden(true)
            TwoLines(title: name, sub: sub)
            Text(on ? "Ligado" : "Falta").font(.body(14, .semibold)).foregroundStyle(on ? Tone.green : Tone.orangeText)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Meu Pluggy

struct ConnectScreen: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Page("Ligar o Meu Pluggy") {
            Lead("Você faz isso uma vez. Depois os gastos chegam sozinhos, todo dia.")
            PluggyForm { dismiss() }.padding(.horizontal, 20).padding(.top, 24)
        }
    }
}

struct PluggyForm: View {
    var done: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var clientId = ""
    @State private var secret = ""
    @State private var items = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var finished = false

    private var ids: [String] { items.split { $0.isWhitespace || $0 == "," || $0 == ";" }.map(String.init) }
    private var ready: Bool { !trim(clientId).isEmpty && !trim(secret).isEmpty && !ids.isEmpty }

    var body: some View {
        if finished { result.transition(.scale(scale: 0.95).combined(with: .opacity)) } else { form }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 24) {
            NumberedStep(number: 1, title: "Conecte seus bancos lá") {
                Text("No site do Meu Pluggy, entre e autorize cada banco. Cartão de outra pessoa precisa da autorização dela, uma vez.")
                Button { if let u = URL(string: "https://meu.pluggy.ai") { openURL(u) } } label: { Label("Abrir o Meu Pluggy", systemImage: "arrow.up.right") }
                    .buttonStyle(.big(.quiet, height: 48))
            }
            NumberedStep(number: 2, title: "Ligue o Acesso à API") {
                Text("No menu Acesso à API, ative e escolha quais bancos o Lastro pode ler.")
            }
            NumberedStep(number: 3, title: "Cole os códigos aqui") {
                VStack(spacing: 14) {
                    Field(label: "Client ID", text: $clientId, prompt: "Código do Meu Pluggy", mono: true)
                    Field(label: "Client Secret", text: $secret, prompt: "Código secreto", mono: true, secret: true)
                    Field(label: "IDs dos bancos", text: $items, prompt: "Cole todos, um por linha", mono: true)
                }
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.body(15, .semibold)).foregroundStyle(Tone.red).transition(.opacity)
            }
            Button { connect() } label: {
                HStack(spacing: 10) {
                    if busy { ProgressView().tint(.white) }
                    Text(busy ? "Lendo os bancos…" : "Ligar")
                }
            }
            .buttonStyle(.big())
            .disabled(!ready || busy)
            Text("Os códigos ficam no seu servidor da versão web, criptografados. O Lastro só lê: não vê sua senha e não move dinheiro.")
                .font(.body(14)).foregroundStyle(Tone.muted).lineSpacing(3)
        }
        .sensoryFeedback(.error, trigger: problem) { $1 != nil }
    }

    private var result: some View {
        let e = store.engine
        return VStack(alignment: .leading, spacing: 0) {
            Text("Bancos ligados").font(.display(32)).foregroundStyle(Tone.ink)
            VStack(spacing: 0) {
                figure(e.understood, "entendi sozinho neste mês")
                figure(e.questions.count, "precisam de você")
                figure(e.unlinkedCards.count, "cartões pra identificar em Bancos")
            }
            .padding(.vertical, 24)
            Button("Continuar", action: done).buttonStyle(.big())
        }
        .sensoryFeedback(.success, trigger: finished)
    }

    private func figure(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("\(n)").font(.display(44)).monospacedDigit().frame(minWidth: 62, alignment: .leading)
            Text(t).font(.body(18, .semibold))
            Spacer()
        }
        .foregroundStyle(Tone.ink)
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Rectangle().fill(Tone.line).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func connect() {
        busy = true
        withAnimation { problem = nil }
        Task {
            defer { busy = false }
            do {
                try await store.connect(PluggyKeys(clientId: trim(clientId), clientSecret: trim(secret), items: ids))
                withAnimation(Motion.card) { finished = true }
            } catch { withAnimation { problem = error.localizedDescription } }
        }
    }
}
