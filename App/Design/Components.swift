import LastroKit
import SwiftUI

// MARK: - Botões

/// Encolhe de leve ao toque.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && !still ? 0.98 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

struct BigStyle: ButtonStyle {
    enum Kind { case primary, quiet, orange, white, plain, danger }
    var kind: Kind = .primary
    var height: CGFloat = 56
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.isEnabled) private var enabled

    private var fill: Color {
        switch kind {
        case .primary: Tone.petrol
        case .quiet: Tone.tile
        case .orange: Tone.orange
        case .white: .white
        case .plain, .danger: .clear
        }
    }

    private var ink: Color {
        switch kind {
        case .primary: .white
        case .quiet, .orange, .white: Tone.ink
        case .plain: Tone.green
        case .danger: Tone.red
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body(17, .bold))
            .multilineTextAlignment(.center)
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: height)
            .padding(.horizontal, 16)
            .background(fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.03 : 0)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == BigStyle {
    static func big(_ kind: BigStyle.Kind = .primary, height: CGFloat = 56) -> BigStyle { BigStyle(kind: kind, height: height) }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
}

/// Uma resposta possível, com uma linha que explica o que acontece.
struct OptionButton: View {
    var title: String
    var detail: String?
    var primary = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body(17, .bold))
                if let detail {
                    Text(detail).font(.body(14)).foregroundStyle(primary ? Tone.onDark : Tone.muted)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .foregroundStyle(primary ? .white : Tone.ink)
            .background(primary ? Tone.petrol : Tone.tile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.press)
    }
}

struct Chip: View {
    var title: String
    var on: Bool
    var fills = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body(fills ? 13 : 14, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, fills ? 6 : 14)
                .frame(maxWidth: fills ? .infinity : nil, minHeight: 44)
                .foregroundStyle(on ? .white : Tone.ink)
                .background(on ? Tone.petrol : Tone.tile, in: Capsule())
        }
        .buttonStyle(.press)
        .animation(Motion.quick, value: on)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Texto e linhas

struct IconTile: View {
    var symbol: String
    var dark = false
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(dark ? .white : Tone.ink)
            .frame(width: 40, height: 40)
            .background(dark ? Tone.darkTile : Tone.tile, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct TwoLines: View {
    var title: String
    var sub: String
    var subColor = Tone.muted
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body(16, .semibold)).foregroundStyle(Tone.ink).lineLimit(2)
            if !sub.isEmpty { Text(sub).font(.body(14)).foregroundStyle(subColor).lineLimit(2) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Amount: View {
    var text: String
    var color = Tone.ink
    init(_ text: String, color: Color = Tone.ink) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.body(16, .semibold)).monospacedDigit().foregroundStyle(color).lineLimit(1).fixedSize()
            .contentTransition(.numericText())
    }
}

/// Linha com fio em cima, como em toda lista do app.
struct Row<Content: View>: View {
    var minHeight: CGFloat = 64
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Tone.line).frame(height: 1) }
            .contentShape(Rectangle())
    }
}

struct NavRow: View {
    var title: String
    var sub: String
    var symbol: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Row {
                IconTile(symbol: symbol)
                TwoLines(title: title, sub: sub)
                Chevron()
            }
        }
        .buttonStyle(.press)
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Tone.muted).accessibilityHidden(true)
    }
}

struct PairRow: View {
    var name: String
    var value: String
    init(_ name: String, _ value: String) { self.name = name; self.value = value }
    var body: some View {
        Row(minHeight: 48) {
            Text(name).font(.body(16)).foregroundStyle(Tone.ink)
            Spacer(minLength: 8)
            Amount(value)
        }
        .accessibilityElement(children: .combine)
    }
}

struct AddRow: View {
    var title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Row {
                Image(systemName: "plus").font(.system(size: 17, weight: .semibold))
                Text(title).font(.body(16, .semibold))
            }
            .foregroundStyle(Tone.green)
        }
        .buttonStyle(.press)
    }
}

struct SwitchRow: View {
    var title: String
    var sub: String = ""
    @Binding var on: Bool
    var body: some View {
        Row {
            Toggle(isOn: $on) { TwoLines(title: title, sub: sub) }.tint(Tone.petrol)
        }
        .sensoryFeedback(.selection, trigger: on)
    }
}

/// Um bloco da tela, com título e margem.
struct Block<Content: View>: View {
    var title: String?
    var note: String?
    var link: String?
    var action: (() -> Void)?
    var top: CGFloat = 32
    @ViewBuilder var content: Content

    init(_ title: String? = nil, note: String? = nil, link: String? = nil, top: CGFloat = 32, action: (() -> Void)? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.link = link
        self.top = top
        self.action = action
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack {
                    Text(title).font(.display(20)).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let link, let action {
                        Button(link, action: action).font(.body(15, .semibold)).foregroundStyle(Tone.green).frame(minHeight: 44)
                    }
                }
                .padding(.bottom, note == nil ? 8 : 2)
            }
            if let note { Text(note).font(.body(15)).foregroundStyle(Tone.soft).padding(.bottom, 12) }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, top)
    }
}

/// Explicação em baixo do título de uma tela.
struct Lead: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.body(16)).foregroundStyle(Tone.soft).lineSpacing(3)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 4)
    }
}

/// Caixa branca com uma informação e, às vezes, uma ação.
struct Tip<Action: View>: View {
    var text: String
    @ViewBuilder var action: Action
    init(_ text: String, @ViewBuilder action: () -> Action) { self.text = text; self.action = action() }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(LocalizedStringKey(text)).font(.body(16)).lineSpacing(3).foregroundStyle(Tone.ink)
            action
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.bottom, 18)
    }
}

extension Tip where Action == EmptyView {
    init(_ text: String) { self.init(text) { EmptyView() } }
}

struct Fact: View {
    var name: String
    var value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.body(14)).foregroundStyle(Tone.muted)
            Text(value).font(.body(18, .bold)).monospacedDigit().foregroundStyle(Tone.ink).contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Números e barras

/// O número grande. Os centavos ficam menores e mais claros.
struct HeroMoney: View {
    var value: Money
    var size: CGFloat = 76
    var ink: Color = .white
    var faded: Color = Color(hex: 0xA9CCC6)

    var body: some View {
        let p = BRL.heroParts(value)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(p.sign + "R$").font(.display(size * 0.37)).padding(.trailing, 8)
            Text(p.integer).font(.display(size)).tracking(-size * 0.045)
                .contentTransition(.numericText(value: Double(value.cents)))
            Text(p.cents).font(.display(size * 0.45)).foregroundStyle(faded)
                .contentTransition(.numericText(value: Double(value.cents)))
        }
        .monospacedDigit()
        .foregroundStyle(ink)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .animation(Motion.number, value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BRL.format(value))
    }
}

/// Barra que cresce quando aparece.
struct Meter: View {
    var progress: Double
    var color = Tone.petrol
    var height: CGFloat = 6
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { g in
            Capsule().fill(Tone.track)
            Capsule().fill(color).frame(width: g.size.width * (shown ? min(max(progress, 0), 1) : 0))
        }
        .frame(height: height)
        .animation(still ? nil : Motion.grow, value: progress)
        .onAppear { withAnimation(still ? nil : Motion.grow.delay(0.1)) { shown = true } }
        .accessibilityHidden(true)
    }
}

/// O saldo de cada dia do mês, do salário até o próximo.
struct BalanceStrip: View {
    var values: [Money]
    var days: Int
    var height: CGFloat = 64
    var grow = true
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let top = max(values.map(\.cents).max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<max(days, values.count), id: \.self) { i in
                let v = i < values.count ? CGFloat(max(values[i].cents, 0)) / CGFloat(top) : 0
                RoundedRectangle(cornerRadius: 2)
                    .fill(i >= values.count ? Tone.waveOff : i == values.count - 1 ? .white : Tone.wave)
                    .frame(maxWidth: .infinity)
                    .frame(height: i >= values.count ? 3 : max(3, (shown || !grow ? v : 0) * height))
                    .animation(still ? nil : Motion.grow.delay(Double(i) * 0.018), value: shown)
            }
        }
        .frame(height: height, alignment: .bottom)
        .onAppear { shown = true }
        .accessibilityHidden(true)
    }
}

struct StepBars: View {
    var count: Int
    var index: Int
    var current = Tone.petrol
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<max(count, 1), id: \.self) { i in
                Capsule().fill(i < index ? Tone.petrol : i == index ? current : Color(hex: 0xCFDAD7)).frame(height: 5)
            }
        }
        .animation(Motion.card, value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Passo \(min(index + 1, count)) de \(count)")
    }
}

/// Menos, valor, mais.
struct StepperRow: View {
    var title: String
    var sub: String
    var symbol: String
    @Binding var value: Money
    var step: Money
    var max: Money?
    @State private var bumps = 0

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                IconTile(symbol: symbol)
                TwoLines(title: title, sub: sub)
            }
            HStack {
                button("minus", "Diminuir \(title)") { value = Swift.max(.zero, value - step) }
                    .disabled(value.cents <= 0)
                Spacer()
                Text(BRL.rounded(value)).font(.display(20, bold: true)).monospacedDigit().foregroundStyle(Tone.ink)
                    .contentTransition(.numericText(value: Double(value.cents)))
                Spacer()
                button("plus", "Aumentar \(title)") { value = value + step }
                    .disabled(max.map { value + step > $0 } ?? false)
            }
            .padding(.leading, 52)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Tone.line).frame(height: 1) }
        .sensoryFeedback(.selection, trigger: bumps)
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button {
            bumps += 1
            withAnimation(Motion.quick) { action() }
        } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Tone.ink)
                .frame(width: 44, height: 44)
                .background(Tone.tile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.press)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

/// Teclado de valor em centavos: os números entram pela direita.
struct Keypad: View {
    @Binding var value: Money
    var height: CGFloat = 52
    @State private var taps = 0
    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "00", "0", "x"]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(keys, id: \.self) { k in
                Button {
                    taps += 1
                    withAnimation(Motion.quick) { press(k) }
                } label: {
                    Group {
                        if k == "x" { Image(systemName: "delete.left").font(.system(size: 20, weight: .medium)) } else { Text(k).font(.display(24, bold: true)) }
                    }
                    .foregroundStyle(Tone.ink)
                    .frame(maxWidth: .infinity, minHeight: height)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.press)
                .buttonRepeatBehavior(k == "x" ? .enabled : .disabled)
                .accessibilityLabel(k == "x" ? "Apagar número" : k)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    private func press(_ k: String) {
        if k == "x" { value = Money(cents: value.cents / 10); return }
        let next = k == "00" ? value.cents * 100 : value.cents * 10 + (Int(k) ?? 0)
        if next <= 99_999_999 { value = Money(cents: next) }
    }
}

/// Quebra os botões em linhas.
struct Flow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(in: proposal.width ?? 350, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = place(in: bounds.width, subviews)
        for (i, s) in subviews.enumerated() {
            s.place(at: CGPoint(x: bounds.minX + p.points[i].x, y: bounds.minY + p.points[i].y), proposal: .unspecified)
        }
    }

    private func place(in width: CGFloat, _ subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, points: [CGPoint] = []
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
        }
        return (CGSize(width: width, height: y + line), points)
    }
}

// MARK: - Formulários

struct Field: View {
    var label: String
    @Binding var text: String
    var prompt = ""
    var keyboard: UIKeyboardType = .default
    var mono = false
    var secret = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.body(15, .semibold)).foregroundStyle(Tone.ink)
            Group {
                if secret { SecureField(prompt, text: $text) } else { TextField(prompt, text: $text, axis: mono ? .vertical : .horizontal) }
            }
            .font(mono ? .system(size: 15, design: .monospaced) : .body(17, .semibold))
            .keyboardType(keyboard)
            .autocorrectionDisabled(mono || keyboard != .default)
            .textInputAutocapitalization(mono ? .never : .sentences)
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(minHeight: 50)
            .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Tone.field, lineWidth: 1) }
            .accessibilityLabel(label)
        }
    }
}

struct FormLabel: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.body(15, .semibold)).foregroundStyle(Tone.ink).frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Money {
    /// Para preencher um campo de texto.
    var fieldText: String { cents == 0 ? "" : BRL.digits(self) }
}

/// Folha padrão: título, fechar e conteúdo que rola.
struct SheetBody<Content: View>: View {
    var title: String
    var sub: String?
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    init(_ title: String, sub: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.sub = sub
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.display(24)).foregroundStyle(Tone.ink).accessibilityAddTraits(.isHeader)
                        if let sub { Text(sub).font(.body(15)).foregroundStyle(Tone.soft) }
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(Tone.ink)
                            .frame(width: 44, height: 44).background(Tone.tile, in: Circle())
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("Fechar")
                }
                content
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Tone.ground)
        .presentationBackground(Tone.ground)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }
}

/// Fundo e rolagem de uma tela aberta por cima de outra.
struct Page<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }.padding(.bottom, 48)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Tone.ground)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}

/// Número do passo e o que fazer nele.
struct NumberedStep<Content: View>: View {
    var number: Int
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)").font(.display(16, bold: true)).foregroundStyle(.white).frame(width: 32, height: 32).background(Tone.petrol, in: Circle())
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.display(18, bold: true)).foregroundStyle(Tone.ink)
                content.font(.body(15)).foregroundStyle(Tone.soft)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CategoryRow: View {
    var line: Engine.CategoryLine
    var action: () -> Void

    private var over: Bool { line.over.cents > 0 }
    private var sub: String {
        if over { return BRL.rounded(line.over) + (line.isLimit ? " acima do limite" : " acima da média") }
        return "Ainda " + BRL.rounded(-line.over) + (line.isLimit ? " livres" : " abaixo da média")
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                IconTile(symbol: line.category.symbol)
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(line.category.name).font(.body(16, .semibold)).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(BRL.rounded(line.spent)).font(.body(16, .semibold)).contentTransition(.numericText())
                        Text((line.isLimit ? "de " : "média ") + BRL.rounded(line.reference)).font(.body(14)).foregroundStyle(Tone.muted)
                    }
                    .foregroundStyle(Tone.ink)
                    Meter(progress: line.progress, color: over ? Tone.red : Tone.petrol)
                    Text(sub).font(.body(14)).foregroundStyle(over ? Tone.red : Tone.muted)
                }
                .monospacedDigit()
            }
            .padding(.vertical, 14)
            .overlay(alignment: .top) { Rectangle().fill(Tone.line).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Mostra os lançamentos")
    }
}
