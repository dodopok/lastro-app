import LastroKit
import SwiftUI

struct CanBuyScreen: View {
    @Environment(AppStore.self) private var store
    @State private var amount = Money.zero
    @State private var times = 1
    /// A última resposta do servidor. Enquanto a próxima não chega, ela fica apagada.
    @State private var answer: Engine.Purchase?
    @State private var problem: String?
    @State private var asking = false

    private struct Ask: Equatable { var amount: Money; var times: Int }

    var body: some View {
        let r = amount.cents > 0 && problem == nil ? answer : nil
        ScrollView {
            VStack(spacing: 0) {
                Text(BRL.format(amount)).font(.display(52)).tracking(-2).monospacedDigit().foregroundStyle(amount.cents == 0 ? Tone.field : Tone.ink)
                    .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText(value: Double(amount.cents)))
                    .padding(.horizontal, 20)
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach([1, 2, 3, 6, 10, 12], id: \.self) { n in
                            Chip(title: n == 1 ? "À vista" : "\(n)x", on: n == times) { withAnimation(Motion.number) { times = n } }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
                .padding(.top, 10)
                verdict(r).padding(.horizontal, 20).padding(.top, 18)
                table(r).padding(.horizontal, 20).padding(.top, 14).opacity(asking && r != nil ? 0.5 : 1)
                Keypad(value: $amount, height: 50).padding(.horizontal, 20).padding(.top, 16)
            }
            .padding(.bottom, 40)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Tone.ground)
        .task(id: Ask(amount: amount, times: times)) { await ask() }
        .navigationTitle("Posso comprar?")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Espera a pessoa parar de digitar e pergunta ao servidor.
    private func ask() async {
        guard amount.cents > 0 else {
            asking = false
            problem = nil
            answer = nil
            return
        }
        asking = true
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        do {
            let r = try await store.canBuy(amount, times: times)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.card) {
                answer = r
                problem = r == nil ? "Atualize o app pra ver esta resposta." : nil
                asking = false
            }
        } catch {
            guard !Task.isCancelled else { return }
            withAnimation(Motion.card) {
                problem = error.localizedDescription
                asking = false
            }
        }
    }

    private func words(_ r: Engine.Purchase?) -> (String, String) {
        guard amount.cents > 0 else { return ("Digite o valor", "Eu comparo com a sobra dos próximos meses.") }
        if let problem { return ("Não deu pra calcular", problem) }
        guard let r, let first = r.months.first else { return ("Calculando", "Comparo com a sobra dos próximos meses.") }
        if asking { return ("Calculando", "Comparo com a sobra dos próximos meses.") }
        let parts = times > 1 ? "São \(times) parcelas de \(BRL.format(r.installment)). " : ""
        switch r.verdict {
        case .fits: return ("Cabe", parts + "A sobra de \(first.cycle.name) fica em \(BRL.rounded(first.with)).")
        case .tight: return ("Cabe, mas aperta", parts + "Sobra pouca folga nos próximos meses.")
        case .no:
            if first.with.cents >= 0 { return ("Melhor não", parts + "\(first.cycle.title) cabe, mas os meses seguintes vão precisar dessa sobra.") }
            return ("Melhor não", parts + "\(first.cycle.title) ficaria \(BRL.rounded(-first.with)) no vermelho.")
        }
    }

    private func verdict(_ r: Engine.Purchase?) -> some View {
        let w = words(r), idle = r == nil || asking, v = r?.verdict ?? .fits
        let fill = idle || v == .tight ? Tone.tile : v == .no ? Tone.redSoft : Tone.petrol
        let ink = idle || v == .tight ? Tone.ink : v == .no ? Tone.redInk : Color.white
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: idle ? "questionmark.circle" : v == .no ? "hand.raised.fill" : v == .tight ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 28)).contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 6) {
                Text(w.0).font(.display(26)).contentTransition(.opacity)
                Text(w.1).font(.body(16)).lineSpacing(3).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .padding(18)
        .frame(minHeight: 116, alignment: .top)
        .background(fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(Motion.card, value: v)
        .animation(Motion.card, value: idle)
        .sensoryFeedback(trigger: idle ? nil : v) { _, new in new == nil ? nil : new == .no ? .warning : .success }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func table(_ r: Engine.Purchase?) -> some View {
        // Antes da resposta, a sobra de cada mês como está.
        let e = store.engine
        let months = r?.months ?? (1...3).map { n in
            let c = e.cycle(n), left = e.forecast(c).left
            return Engine.Purchase.Month(cycle: c, without: left, with: left)
        }
        return Grid(horizontalSpacing: 14, verticalSpacing: 0) {
            GridRow {
                Text("Sobra em").gridColumnAlignment(.leading)
                Text("sem comprar").gridColumnAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                Text("comprando").gridColumnAlignment(.trailing)
            }
            .font(.body(14)).foregroundStyle(Tone.muted).padding(.bottom, 6)
            ForEach(months.prefix(3)) { m in
                Rectangle().fill(Tone.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                GridRow {
                    Text(m.cycle.title).font(.body(16, .semibold))
                    Text(BRL.rounded(m.without)).font(.body(16))
                    Text(BRL.rounded(m.with)).font(.body(16, .semibold)).foregroundStyle(m.with.isNegative ? Tone.red : Tone.ink)
                        .contentTransition(.numericText(value: Double(m.with.cents)))
                }
                .foregroundStyle(Tone.ink).monospacedDigit().padding(.vertical, 9)
            }
        }
    }
}
