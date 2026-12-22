import LastroKit
import SwiftUI

struct SettingsScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Lock.self) private var lock
    @Environment(\.openSheet) private var openSheet
    @State private var picking = false
    @State private var file: IncomingFile?
    @State private var exported: ExportFile?
    @State private var erasing = false

    var body: some View {
        let e = store.engine, d = store.data
        Page("Ajustes") {
            if store.isDemo {
                Block(top: 12) {
                    Tip("Você está vendo **dados de exemplo**. Saia pra começar com os seus.") {
                        Button("Começar com os meus") { erase() }.buttonStyle(.big(.orange, height: 50))
                    }
                }
            }
            Block("Seu dinheiro", top: 12) {
                NavRow(title: "Entradas", sub: "\(BRL.rounded(e.income(in: e.next))) em \(e.next.name)", symbol: "wallet.bifold") { router.go(.entradas) }
                NavRow(title: "Contas fixas", sub: "\(d.bills.count) contas, \(BRL.rounded(e.forecast(e.next).bills)) em \(e.next.name)", symbol: "calendar.badge.checkmark") { router.tab = .contas }
                NavRow(title: "Limites do dia a dia", sub: e.limitsTotal.cents > 0 ? "\(BRL.rounded(e.limitsTotal)) por mês" : "Ainda sem limite", symbol: "slider.horizontal.3") { router.go(.limites) }
                if d.partner != nil {
                    NavRow(title: store.partnerName, sub: "Mesada, faturas e Pix", symbol: "gift") { router.go(.parceiro) }
                } else {
                    NavRow(title: "Dividir com alguém", sub: "Mesada, faturas e Pix em casal", symbol: "gift") { openSheet(.parceiro) }
                }
                NavRow(title: "Cartões e dívidas", sub: "\(d.cards.count) cartões", symbol: "creditcard") { router.go(.cartoes) }
                Menu {
                    Picker("O mês começa com", selection: Binding(get: { store.anchor?.id ?? "" }, set: { id in store.change { $0.settings.anchorIncomeId = id } })) {
                        ForEach(d.incomes) { Text($0.name).tag($0.id) }
                    }
                } label: {
                    Row {
                        IconTile(symbol: "calendar")
                        TwoLines(title: "O mês começa com", sub: store.anchor?.name ?? "Dia 1º")
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(Tone.muted)
                    }
                }
                .disabled(d.incomes.isEmpty)
            }
            Block("Bancos") {
                NavRow(title: "Gastos na hora", sub: "Avisos do banco no iPhone", symbol: "bolt") { router.go(.avisos) }
                NavRow(title: "Bancos e regras", sub: "\(d.rules.count) regras aprendidas", symbol: "building.columns") { router.go(.bancos) }
            }
            Block("Avisos") {
                SwitchRow(title: "Lembretes", sub: "Conferir à noite, preparar o mês e resumo de segunda", on: setting(\.reminder, needsPermission: true))
                SwitchRow(title: "Limites", sub: "Quando uma categoria vai acabar ou passou", on: setting(\.limitAlert, needsPermission: true))
            }
            Block("App") {
                NavRow(title: "Versão web", sub: store.server.map { store.serverError ?? "Ligada a \($0.host)" } ?? "Onde seus dados ficam", symbol: "laptopcomputer.and.iphone") { router.go(.web) }
                SwitchRow(title: "Face ID ao abrir", sub: "Esconde os valores na troca de apps", on: Binding(get: { d.settings.lock }, set: { on in
                    Task { if await lock.confirm("Mudar o Face ID do Lastro") { store.change { $0.settings.lock = on } } }
                }))
                action("Importar extrato, fatura ou dados", "square.and.arrow.down") { picking = true }
                action("Exportar tudo", "square.and.arrow.up") {
                    do { exported = ExportFile(url: try store.export()) } catch { store.say("Não consegui criar o arquivo.") }
                }
                action(store.isDemo ? "Sair do exemplo" : "Sair deste iPhone", "rectangle.portrait.and.arrow.right", danger: true) { erasing = true }
            }
            Text("Seus dados e as contas ficam no seu servidor da versão web, criptografados. O iPhone guarda a última leitura pra abrir sem internet.")
                .font(.body(14)).foregroundStyle(Tone.muted).lineSpacing(3).padding(.horizontal, 20).padding(.top, 20)
        }
        .importer($picking, into: $file, store: store)
        .incoming($file)
        .sheet(item: $exported) { f in ShareSheet(url: f.url).presentationDetents([.medium, .large]) }
        .confirmationDialog(store.isDemo ? "Sair do exemplo?" : "Sair deste iPhone?", isPresented: $erasing, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { erase() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text(store.isDemo ? "Você volta pra tela de início e entra com os seus dados." : store.leavingText) }
    }

    private func erase() {
        router.home()
        store.leaveServer()
    }

    private func setting(_ k: WritableKeyPath<Settings_, Bool>, needsPermission: Bool) -> Binding<Bool> {
        Binding(get: { store.data.settings[keyPath: k] }, set: { on in
            store.change { $0.settings[keyPath: k] = on }
            if on, needsPermission {
                Task { if !(await Notifier.ask()) { store.say("Libere os avisos do Lastro nos Ajustes do iPhone.") } }
            }
        })
    }

    private func action(_ title: String, _ symbol: String, danger: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Row {
                IconTile(symbol: symbol)
                Text(title).font(.body(16, .semibold)).foregroundStyle(danger ? Tone.red : Tone.ink)
                Spacer()
            }
        }
        .buttonStyle(.press)
    }
}

typealias Settings_ = LastroKit.Settings

struct ExportFile: Identifiable {
    var url: URL
    var id: URL { url }
}

struct ShareSheet: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}
