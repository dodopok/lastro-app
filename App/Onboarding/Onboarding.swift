import LastroKit
import SwiftUI

/// Do primeiro toque até a tela Hoje. Cada passo explica uma coisa só e quase todos podem ser pulados.
struct Onboarding: View {
    enum Step: Int, CaseIterable { case welcome, salary, bills, daily, notices, bank, done }

    @Environment(AppStore.self) private var store
    @Environment(Lock.self) private var lock
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var step = Step.welcome
    @State private var forward = true
    @State private var picking = false
    @State private var entering = false
    @State private var file: IncomingFile?
    /// O que a pessoa ia fazer quando precisou entrar no servidor.
    @State private var after: (() -> Void)?

    var body: some View {
        ZStack {
            (step == .welcome || step == .done ? Tone.petrol : Tone.ground).ignoresSafeArea()
            VStack(spacing: 0) {
                if step != .welcome, step != .done { top }
                ZStack {
                    screen.id(step).transition(slide)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
        }
        .animation(.smooth(duration: 0.4), value: step)
        .host()
        .sensoryFeedback(.impact(weight: .light), trigger: step)
        .importer($picking, into: $file, store: store)
        .onChange(of: file?.id) { take() }
        .sheet(isPresented: $entering) { WebEntry(address: "") { entered() }.presentationDetents([.large]) }
        .onChange(of: store.data.incomes.count) { old, new in
            // O arquivo também pode chegar por "Abrir com".
            if step == .welcome, old == 0, new > 0 { move(.salary) }
        }
        .onAppear {
            #if DEBUG
            let a = ProcessInfo.processInfo.arguments
            if store.frozen, let i = a.firstIndex(of: "-passo"), a.indices.contains(i + 1), let n = Int(a[i + 1]), let s = Step(rawValue: n) { step = s }
            #endif
        }
    }

    private var slide: AnyTransition {
        still ? .opacity : .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                       removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private var top: some View {
        HStack(spacing: 12) {
            Button { move(Step(rawValue: step.rawValue - 1) ?? .welcome) } label: {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44)
            }
            .foregroundStyle(Tone.ink)
            .accessibilityLabel("Voltar")
            StepBars(count: 5, index: step.rawValue - 1)
            Text("\(step.rawValue) de 5").font(.body(14, .semibold)).foregroundStyle(Tone.muted).monospacedDigit().contentTransition(.numericText())
        }
        .padding(.leading, 12)
        .padding(.trailing, 20)
    }

    @ViewBuilder
    private var screen: some View {
        switch step {
        case .welcome: Welcome(open: { signedIn { picking = true } }, web: { after = nil; entering = true }, blank: { signedIn { move(.salary) } }, demo: { store.useDemo() })
        case .salary: OnSalary { move(.bills) }
        case .bills: OnBills { move(.daily) }
        case .daily: OnDaily { move(.notices) }
        case .notices: OnNotices { move(.bank) }
        case .bank: OnBank { move(.done) }
        case .done: OnDone(finish: finish)
        }
    }

    private func move(_ s: Step) {
        forward = s.rawValue > step.rawValue
        withAnimation(.smooth(duration: 0.4)) { step = s }
    }

    /// Os dados moram no servidor, então montar tudo aqui começa por entrar nele.
    private func signedIn(_ then: @escaping () -> Void) {
        if store.server != nil { then() } else {
            after = then
            entering = true
        }
    }

    /// No começo só o arquivo do Lastro faz sentido. Extrato entra depois.
    private func take() {
        guard let f = file else { return }
        file = nil
        Task {
            let ok = f.content.content.kind == .lastro ? await store.replace(with: f.content, start: true) : await store.add(f.content, cardId: nil)
            if ok { move(.salary) }
        }
    }

    /// Quem já montou tudo na web cai direto no app, e só falta ligar os avisos deste iPhone.
    private func entered() {
        entering = false
        if store.data.settings.onboarded {
            router.home()
            router.go(.avisos)
        } else if let then = after {
            after = nil
            then()
        } else if step == .welcome {
            move(.salary)
        }
    }

    private func finish(_ useLock: Bool) {
        if useLock { Task { await lock.unlock() } }
        store.change {
            $0.settings.lock = useLock
            $0.settings.onboarded = true
        }
    }
}

// MARK: - 0. Boas-vindas

private struct Welcome: View {
    var open: () -> Void
    var web: () -> Void
    var blank: () -> Void
    var demo: () -> Void
    @State private var day = 0
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    /// Um mês de exemplo: o salário cai e o saldo desce até o próximo.
    private static let month: [Money] = [92, 78, 64, 60, 55, 52, 49, 47, 43, 41, 38, 36, 33, 31, 29, 27, 26, 24, 22, 20, 19, 17, 15, 14, 12, 11, 9, 8].map { Money(cents: $0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 24)
            Text("Pode gastar hoje").font(.body(17, .semibold)).foregroundStyle(Tone.onDark)
            HeroMoney(value: Money(cents: 14_200 - day * 262), size: 72)
            BalanceStrip(values: Array(Self.month.prefix(max(day, 1))), days: Self.month.count, height: 110, grow: false).padding(.top, 20)
                .animation(still ? nil : .snappy(duration: 0.2), value: day)
            HStack {
                Text("Salário")
                Spacer()
                Text("Próximo")
            }
            .font(.body(13)).foregroundStyle(Tone.onDark).padding(.top, 10)
            Spacer(minLength: 24)
            Group {
                Text("Um número por dia, até o próximo salário").font(.display(36)).tracking(-1).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                Text("O Lastro lê seu banco, separa as contas e diz quanto sobra pra hoje.").font(.body(17)).foregroundStyle(Tone.onDark).lineSpacing(3).padding(.top, 12)
            }
            .opacity(shown ? 1 : 0)
            .offset(y: shown || still ? 0 : 16)
            VStack(spacing: 6) {
                Button("Abrir meu arquivo de início", action: open).buttonStyle(.big(.orange))
                Button("Já uso na web", action: web).buttonStyle(WelcomeQuiet())
                Button("Começar do zero", action: blank).buttonStyle(WelcomeQuiet())
                Button("Ver com dados de exemplo", action: demo).buttonStyle(WelcomeQuiet())
            }
            .padding(.top, 28)
            .opacity(shown ? 1 : 0)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .task {
            withAnimation(.smooth(duration: 0.7).delay(still ? 0 : 0.35)) { shown = true }
            if still { day = 14; return }
            for d in 1...14 {
                try? await Task.sleep(for: .milliseconds(95))
                if Task.isCancelled { return }
                day = d
            }
        }
    }
}

private struct WelcomeQuiet: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body(16, .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - Molde dos passos

private struct StepPage<Content: View, Footer: View>: View {
    var title: String
    var sub: String
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.display(30)).tracking(-0.6).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
                Text(sub).font(.body(16)).foregroundStyle(Tone.soft).lineSpacing(3).padding(.top, 8).padding(.bottom, 20)
                content
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 4) { footer }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8).background(Tone.ground)
        }
    }
}

// MARK: - 1. Salário

private struct OnSalary: View {
    var next: () -> Void
    @Environment(AppStore.self) private var store
    @State private var name = ""
    @State private var value = ""
    @State private var rule = PayRule.businessDay(5)

    var body: some View {
        if store.data.incomes.isEmpty {
            StepPage(title: "Quando cai seu salário?", sub: "Seu mês começa nesse dia, não no dia 1º. É a data que manda no resto.") {
                VStack(alignment: .leading, spacing: 14) {
                    Field(label: "Quem paga", text: $name, prompt: "Nome da empresa")
                    Field(label: "Quanto cai, em R$", text: $value, prompt: "0,00", keyboard: .decimalPad)
                    RulePicker(rule: $rule)
                }
            } footer: {
                Button("Continuar") { save() }.buttonStyle(.big()).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (BRL.parse(value)?.cents ?? 0) == 0)
            }
        } else {
            StepPage(title: "É isso que entra?", sub: "Seu mês começa quando cai o \(store.anchor?.name ?? "salário"). O próximo é \(store.engine.next.start.full).") {
                IncomeList(cycle: store.engine.next)
            } footer: { Button("Está certo", action: next).buttonStyle(.big()) }
        }
    }

    private func save() {
        let who = name.trimmingCharacters(in: .whitespaces)
        let i = Income(name: "Salário \(who)", amount: BRL.parse(value) ?? .zero, rule: rule, matchers: [who])
        store.change {
            $0.incomes = [i]
            $0.settings.anchorIncomeId = i.id
        }
    }
}

// MARK: - 2. Contas

private struct OnBills: View {
    var next: () -> Void
    @Environment(AppStore.self) private var store
    private static let common: [(String, Cat)] = [("Aluguel", .casa), ("Condomínio", .casa), ("Luz", .casa), ("Água", .casa), ("Gás", .casa), ("Internet", .casa),
                                                  ("Celular", .casa), ("Escola", .familia), ("Plano de saúde", .saude), ("Academia", .saude), ("Empréstimo", .dividas), ("Financiamento", .dividas)]

    var body: some View {
        let bills = store.data.bills
        StepPage(title: bills.isEmpty ? "O que você paga todo mês?" : "Estas contas estão certas?",
                 sub: bills.isEmpty ? "Toque nas que você tem. O valor você põe depois de tocar." : "Eu separo esse dinheiro antes de dizer quanto dá pra gastar.") {
            if store.data.transactions.isEmpty {
                Flow {
                    ForEach(Self.common.filter { x in !bills.contains { $0.name == x.0 } }, id: \.0) { x in
                        Chip(title: "+ \(x.0)", on: false) {
                            let b = Bill(name: x.0, category: x.1, amount: .zero, incomeId: store.anchor?.id)
                            store.change { $0.bills.append(b) }
                        }
                    }
                }
                .padding(.bottom, 18)
            }
            if bills.contains(where: { $0.amount.cents == 0 }) {
                Text("Toque em cada uma pra pôr o valor.").font(.body(15, .semibold)).foregroundStyle(Tone.orangeText).padding(.bottom, 8)
            }
            BillList(cycle: store.engine.next)
        } footer: {
            Button(bills.isEmpty ? "Pular por enquanto" : "Continuar", action: next).buttonStyle(.big(bills.isEmpty ? .quiet : .primary))
        }
    }
}

// MARK: - 3. Dia a dia

private struct OnDaily: View {
    var next: () -> Void
    @Environment(AppStore.self) private var store
    var body: some View {
        let e = store.engine
        StepPage(title: "Quanto vai pro dia a dia?",
                 sub: e.flexAverage.cents > 0 ? "Você gasta \(BRL.rounded(e.flexAverage)) por mês, em média. Os limites valem a partir de \(e.next.start.long)." : "Mercado, delivery, transporte e saídas. Dá pra mudar quando quiser.") {
            LimitsEditor()
        } footer: {
            let left = e.forecast(e.next).left
            HStack {
                Text("Sobra em \(e.next.name)").font(.body(15)).foregroundStyle(Tone.soft)
                Spacer()
                Text(BRL.rounded(left)).font(.display(20)).monospacedDigit().foregroundStyle(left.isNegative ? Tone.red : Tone.ink).contentTransition(.numericText(value: Double(left.cents)))
            }
            .padding(.bottom, 8)
            Button("Continuar", action: next).buttonStyle(.big())
        }
    }
}

// MARK: - 4. Avisos

private struct OnNotices: View {
    var next: () -> Void
    @Environment(AppStore.self) private var store
    @State private var allowed = false

    var body: some View {
        StepPage(title: "Gastos na hora, de graça", sub: "O aviso do banco chega no iPhone e o Lastro anota em segundos.") {
            VStack(alignment: .leading, spacing: 22) {
                Button { Task { allowed = await Notifier.ask() } } label: {
                    Label(allowed ? "Lembretes ligados" : "Deixar o Lastro me lembrar", systemImage: allowed ? "checkmark" : "bell")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.big(.quiet, height: 52))
                .disabled(allowed)
                .sensoryFeedback(.success, trigger: allowed)
                NoticeGuide()
            }
        } footer: {
            Button("Continuar", action: next).buttonStyle(.big())
            Button("Faço isso depois", action: next).buttonStyle(.big(.plain, height: 44))
        }
        .task { if !store.frozen { allowed = await Notifier.allowed() } }
    }
}

// MARK: - 5. Banco

private struct OnBank: View {
    var next: () -> Void
    @Environment(AppStore.self) private var store
    var body: some View {
        StepPage(title: "Ligue o Meu Pluggy", sub: "Uma vez por dia ele lê seus bancos, confirma os avisos e completa o que faltou.") {
            PluggyForm(done: next)
        } footer: {
            if !store.hasKeys { Button("Faço isso depois", action: next).buttonStyle(.big(.plain, height: 48)) }
        }
    }
}

// MARK: - 6. Pronto

private struct OnDone: View {
    var finish: (Bool) -> Void
    @Environment(AppStore.self) private var store
    @State private var useLock = true
    @State private var shown = false

    var body: some View {
        let e = store.engine
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Image(systemName: "checkmark").font(.system(size: 34, weight: .bold)).foregroundStyle(Tone.ink).symbolEffect(.bounce, value: shown)
                .frame(width: 76, height: 76).background(Tone.orange, in: Circle())
                .scaleEffect(shown ? 1 : 0.4).opacity(shown ? 1 : 0)
            Text(store.data.accounts.isEmpty ? "Tudo pronto" : "Hoje dá pra gastar").font(store.data.accounts.isEmpty ? .display(40) : .body(17, .semibold))
                .foregroundStyle(store.data.accounts.isEmpty ? .white : Tone.onDark).padding(.top, 26)
            if !store.data.accounts.isEmpty { HeroMoney(value: shown ? e.safe.perDay : .zero) }
            Text(e.questions.isEmpty ? "Assim que o primeiro gasto chegar, ele aparece aqui." : "Tenho \(e.questions.count) perguntas rápidas pra deixar tudo certo.")
                .font(.body(17)).foregroundStyle(Tone.onDark).lineSpacing(3).padding(.top, 12)
            Spacer()
            Toggle(isOn: $useLock) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pedir Face ID ao abrir").font(.body(16, .semibold)).foregroundStyle(.white)
                    Text("Só você vê seus valores").font(.body(14)).foregroundStyle(Tone.onDark)
                }
            }
            .tint(Tone.wave)
            .padding(16)
            .background(Tone.darkTile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Button("Começar") { finish(useLock) }.buttonStyle(.big(.white)).padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.55).delay(0.25)) { shown = true } }
        .sensoryFeedback(.success, trigger: shown)
    }
}
