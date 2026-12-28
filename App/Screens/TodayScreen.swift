import LastroKit
import SwiftUI

struct TodayScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.openSheet) private var openSheet
    @Environment(\.zoom) private var zoom

    @State private var day: Int?
    @State private var spend: Int?

    private var e: Engine { store.engine }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                attention
                if !e.alerts.isEmpty {
                    Block("Pra resolver", top: 20) { VStack(spacing: 12) { ForEach(e.alerts) { AlertCard(alert: $0) } } }
                }
                if let r = e.rhythm {
                    Block("Seu ritmo em \(r.name)", link: "Ver o mês", action: { router.showMonth(nil) }) { RhythmCard(rhythm: r) }
                }
                if !e.week.isEmpty { Block("Próximos 7 dias") { WeekCard(days: e.week) } }
                Block(top: 28) { SubscriptionsCard(subs: e.subscriptions) { router.go(.assinaturas) } }
                HStack(spacing: 10) {
                    ShortcutTile(title: "Recebi", symbol: "banknote") { openSheet(.recebi) }
                    ShortcutTile(title: "Anotar gasto", symbol: "square.and.pencil") { openSheet(.dinheiro) }
                    ShortcutTile(title: plan?.done == true ? "\(e.next.title) pronto" : "Preparar \(e.next.name)", symbol: "calendar.badge.checkmark") { router.cover = .preparar }
                        .zoomSource("preparar", in: zoom)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                VStack(spacing: 0) {
                    NavRow(title: "Posso comprar?", sub: "Veja o efeito nos próximos meses", symbol: "plus.forwardslash.minus") { router.go(.comprar) }
                    NavRow(title: "Conselhos", sub: e.advice.first?.title ?? "Aparecem quando houver gastos", symbol: "lightbulb") { router.go(.conselhos) }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
            }
            .padding(.bottom, 40)
        }
        .background(Tone.ground)
        .refreshable { await store.sync(manual: true) }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Tone.petrol, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(e.today.full.prefix(1).uppercased() + e.today.full.dropFirst())
                    .font(.body(16, .semibold)).foregroundStyle(.white)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Ajustes", systemImage: "gearshape") { router.go(.ajustes) }
            }
        }
    }

    private var plan: MonthPlan? { store.data.plans[e.next.key] }

    // MARK: Topo

    /// O dia que o dedo está lendo na curva, e o valor do "e se".
    private var tested: Outlook.Test? { e.outlook?.whatIf.first { $0.amount.cents == spend } }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Pode gastar hoje").font(.body(17, .semibold)).foregroundStyle(Tone.onDark)
            HeroMoney(value: tested?.perDay ?? e.safe.perDay).padding(.top, 2)
            if let o = e.outlook {
                readout(o).font(.body(15)).foregroundStyle(Tone.onDark).lineSpacing(3)
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .topLeading).padding(.top, 8)
                BalanceCurve(outlook: o, spend: tested?.amount ?? .zero, day: $day).padding(.top, 12)
                WhatIfRow(tests: o.whatIf, spend: $spend).padding(.top, 14)
            } else {
                Text(explain).font(.body(15)).foregroundStyle(Tone.onDark).lineSpacing(3).padding(.top, 8)
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Sobe além da tela para o puxão mostrar petróleo, não o fundo claro.
        .background(alignment: .bottom) { Tone.petrol.frame(height: 1400) }
    }

    private func readout(_ o: Outlook) -> Text {
        var text = o.why, strong = o.insight
        if let day, o.days.indices.contains(day) {
            let p = o.days[day], late = day > o.now
            text = "\(p.day.long), \(late ? "deve ter" : "tinha") \(BRL.rounded(late ? p.balance - (tested?.amount ?? .zero) : p.balance))."
            strong = p.note ?? ""
        } else if let tested {
            text = tested.text
            strong = tested.insight
        }
        return Text("\(text) \(Text(strong).font(.body(15, .bold)).foregroundStyle(.white))")
    }

    private var explain: String {
        let days = e.daysToNext == 1 ? "falta 1 dia" : "faltam \(e.daysToNext) dias"
        guard !store.data.accounts.isEmpty else { return "Ligue o banco ou traga um extrato pra eu saber quanto tem na conta." }
        let has = "Tem \(BRL.format(e.balance)) na conta e \(days) pro próximo salário."
        let open = e.safe.openBills.cents > 0 ? " Já separei \(BRL.rounded(e.safe.openBills)) pras contas em aberto." : ""
        switch e.safe.reason {
        case .balance: return has + open
        case .limit: return "É o que cabe nos seus limites. " + has
        case .over: return "Os limites de \(e.current.name) já acabaram e \(days) pro próximo salário."
        case .empty: return "O que está na conta já tem destino. " + has + open
        }
    }

    // MARK: O que precisa da pessoa

    @ViewBuilder
    private var attention: some View {
        let n = e.questions.count
        if store.isStale {
            band(store.signedOut ? "Entre de novo pra atualizar" : "Sem contato com a web", store.lastReading, Tone.tile) {
                if store.signedOut { router.go(.web) } else { Task { await store.sync(manual: true) } }
            }
        }
        if store.isDemo {
            band("Você está vendo dados de exemplo", "Toque pra usar os seus", Tone.tile) { router.go(.ajustes) }
        }
        if let b = store.data.items.first(where: \.needsAttention) {
            band("\(b.name) parou de atualizar", "Entre no Meu Pluggy e autorize de novo", Tone.orange) { router.go(.bancos) }
        }
        let bills = e.payNow
        if !bills.isEmpty {
            band(bills.count == 1 ? "1 conta pra pagar" : "\(bills.count) contas pra pagar", "\(BRL.rounded(bills.sum(\.amount))). Eu copio o Pix de cada uma", Tone.orange) { router.go(.pagar) }
        }
        if n > 0 {
            band(n == 1 ? "1 coisa pra conferir" : "\(n) coisas pra conferir", "O resto eu já entendi sozinho", Tone.orange) {
                router.cover = .conferir
            }
            .zoomSource("conferir", in: zoom)
        }
    }

    private func band(_ title: String, _ sub: String, _ fill: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.display(20)).contentTransition(.numericText())
                    Text(sub).font(.body(14))
                }
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 17, weight: .bold)).accessibilityHidden(true)
            }
            .foregroundStyle(Tone.ink)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(fill)
        }
        .buttonStyle(.press)
    }
}

extension AppStore {
    /// "Esta é a leitura de 22 de dezembro, às 18:05"
    var lastReading: String {
        guard let readAt else { return "Esta é a última leitura" }
        let time = readAt.formatted(.dateTime.hour().minute().locale(Locale(identifier: "pt_BR")))
        return "Esta é a leitura de \(Day(date: readAt).long), às \(time)"
    }
}

/// Algo com prazo. Traz o que fazer e some quando está resolvido.
private struct AlertCard: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.openSheet) private var openSheet
    var alert: LastroKit.Alert

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(alert.title).font(.display(19)).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
            Text(alert.body).font(.body(15)).foregroundStyle(Tone.soft).lineSpacing(3)
            if let id = alert.billId, let month = alert.month, let b = store.data.bills.first(where: { $0.id == id }) {
                HStack(spacing: 10) {
                    Button("Já paguei") {
                        store.change("\(b.name): paga") { d in if let i = d.bills.firstIndex(where: { $0.id == id }) { d.bills[i].marks[month] = .paid } }
                    }
                    .buttonStyle(.big(.quiet, height: 50))
                    Button("Ver a conta") { openSheet(.conta(id)) }.buttonStyle(.big(.plain, height: 50))
                }
                .padding(.top, 6)
            }
            if let c = alert.category {
                Button("Ver os gastos") { router.show(.categoria(c)) }.buttonStyle(.big(.quiet, height: 50)).padding(.top, 6)
            }
        }
        .monospacedDigit()
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            // Laranja só no que já passou ou não cabe.
            if alert.kind == .late || alert.kind == .short { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Tone.orange, lineWidth: 2) }
        }
    }
}
