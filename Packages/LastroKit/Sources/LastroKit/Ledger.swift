import Foundation

/// O que o servidor confirmou e as mudanças que ainda estão a caminho. A tela mostra os dois juntos.
/// Quem manda e recebe é o app. Aqui fica só a ordem, para poder testar sem rede.
public struct Ledger {
    public typealias Edit = (inout AppData) -> Void

    public struct Step {
        public let id: Int
        var edit: Edit
        var action: Action?
        /// O passo que este desfaz.
        var undoes: Int?
        /// Vai num pedido só dele, para poder ser desfeito sozinho.
        var alone: Bool
    }

    public enum Request {
        case change([Int], ChangeRequest)
        case undo(Int, before: Int, after: Int)

        public var ids: [Int] {
            switch self {
            case .change(let ids, _): ids
            case .undo(let id, _, _): [id]
            }
        }
    }

    public private(set) var confirmed: AppData
    public private(set) var steps: [Step] = []
    private var last = 0
    /// Os números do servidor antes e depois de cada passo que dá para desfazer.
    private var revs: [Int: (before: Int, after: Int)] = [:]

    public init(_ data: AppData) { confirmed = data }

    /// O confirmado com tudo que ainda está a caminho.
    public var shown: AppData {
        var d = confirmed
        for s in steps { s.edit(&d) }
        return d
    }

    /// A mudança é refeita se chegar uma versão nova no meio, então `edit` precisa dar o mesmo resultado sempre.
    @discardableResult
    public mutating func add(action: Action? = nil, alone: Bool = false, _ edit: @escaping Edit) -> Int {
        last += 1
        steps.append(Step(id: last, edit: edit, action: action, alone: alone || action != nil))
        return last
    }

    /// `before` é o que a tela mostrava antes do passo.
    public mutating func undo(_ id: Int, showing before: AppData) {
        last += 1
        steps.append(Step(id: last, edit: { $0 = before }, undoes: id, alone: true))
    }

    /// O próximo pedido. Mudanças simples seguidas vão juntas.
    public mutating func next() throws -> Request? {
        while let first = steps.first {
            if let id = first.undoes {
                // Sem os números, a mudança nem chegou a ser gravada.
                guard let r = revs[id] else { steps.removeFirst(); continue }
                return .undo(first.id, before: r.before, after: r.after)
            }
            let batch = first.alone ? [first] : Array(steps.prefix { !$0.alone })
            var d = confirmed
            for s in batch { s.edit(&d) }
            let sends = first.action?.isPreviewed != true
            let patch = sends ? try Patch(from: confirmed, to: d) : nil
            if first.action == nil, patch?.isEmpty != false { steps.removeFirst(batch.count); continue }
            return .change(batch.map(\.id), ChangeRequest(patch: patch, action: first.action))
        }
        return nil
    }

    /// O servidor gravou estes passos e devolveu a versão nova.
    public mutating func accept(_ ids: [Int], data: AppData, before: Int, after: Int) {
        for id in ids { revs[id] = (before, after) }
        steps.removeAll { ids.contains($0.id) }
        confirmed = data
    }

    /// Chegou uma versão nova sem ser resposta de um pedido.
    public mutating func replace(_ data: AppData) { confirmed = data }

    /// Não deu para gravar: volta ao que está confirmado.
    public mutating func drop() { steps = [] }
}
