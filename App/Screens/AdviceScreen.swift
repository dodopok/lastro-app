import LastroKit
import SwiftUI

struct AdviceScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let list = store.engine.advice
        Page("Conselhos") {
            Lead("Do maior pro menor efeito, com os números do seu extrato.")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { n, a in
                    card(a).appear(n)
                }
                if list.isEmpty {
                    Text("Com um mês de gastos eu já consigo te dar conselhos.").font(.body(16)).foregroundStyle(Tone.soft).padding(.vertical, 32)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
        }
    }

    private func card(_ a: Advice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(a.title).font(.display(23)).tracking(-0.4).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
            Text(a.body).font(.body(16)).foregroundStyle(Tone.soft).lineSpacing(4)
            action(a)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 24)
        .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0xCBD7D4)).frame(height: 1) }
    }

    @ViewBuilder
    private func action(_ a: Advice) -> some View {
        let next = store.engine.next
        switch a.kind {
        case .dayToDay:
            Button("Definir limites") { router.go(.limites) }.buttonStyle(.big())
        case .topCategory(let c):
            let cut = Money(cents: Int((Double(store.engine.average(c).cents) * 2 / 3 / 5_000).rounded()) * 5_000)
            if store.data.limit(c).cents > 0, store.data.limit(c) <= cut {
                done("Seu limite já é \(BRL.rounded(store.data.limit(c)))")
            } else {
                Button("Usar em \(next.name)") {
                    let had = store.engine.limitsActive
                    store.change("\(c.name) de \(next.name): \(BRL.rounded(cut))") { d in
                        d.limits[c.rawValue] = cut
                        if !had, d.settings.limitsFrom == nil { d.settings.limitsFrom = next.start }
                    }
                }
                .buttonStyle(.big(.quiet, height: 50))
            }
        case .oneOff(let id):
            let extra = store.income(id)?.extras[next.key]?.amount ?? .zero
            if (store.data.plans[next.key]?.reserve ?? .zero) >= extra {
                done("Já está na reserva de \(next.name)")
            } else {
                Button("Pôr na reserva de \(next.name)") {
                    store.change("Reserva de \(next.name): \(BRL.rounded(extra))") { d in
                        var p = d.plans[next.key] ?? MonthPlan()
                        p.reserve = extra
                        d.plans[next.key] = p
                    }
                }
                .buttonStyle(.big())
            }
        case .dry(let list):
            VStack(spacing: 10) {
                ForEach(list, id: \.cycle.key) { x in
                    HStack(spacing: 10) {
                        Text(x.cycle.title).frame(width: 92, alignment: .leading)
                        Meter(progress: Double(x.days) / Double(max(x.cycle.length, 1)), height: 10)
                        Text(x.days == 1 ? "1 dia" : "\(x.days) dias").frame(width: 62, alignment: .trailing)
                    }
                    .font(.body(15, .semibold)).foregroundStyle(Tone.ink)
                }
            }
        case .installments:
            Button("Ver parcelas") { router.go(.cartoes) }.buttonStyle(.big(.quiet, height: 50))
        case .unlabeled:
            Button("Dizer o que foi") { router.go(.parceiro) }.buttonStyle(.big(.quiet, height: 50))
        case .overLimit(let c):
            Button("Ver os gastos") { router.show(.categoria(c)) }.buttonStyle(.big(.quiet, height: 50))
        }
    }

    private func done(_ t: String) -> some View {
        Label(t, systemImage: "checkmark").font(.body(16, .semibold)).foregroundStyle(Tone.green).transition(.scale.combined(with: .opacity))
    }
}

/// Entra de baixo para cima, um depois do outro.
private struct Appear: ViewModifier {
    var index: Int
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.opacity(on ? 1 : 0).offset(y: on || still ? 0 : 18)
            .onAppear { withAnimation(Motion.grow.delay(still ? 0 : Double(min(index, 6)) * 0.07)) { on = true } }
    }
}

extension View {
    func appear(_ index: Int) -> some View { modifier(Appear(index: index)) }
}
