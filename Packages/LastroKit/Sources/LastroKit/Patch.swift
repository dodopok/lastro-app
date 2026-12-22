import Foundation

/// Um valor JSON qualquer.
public enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), int(Int), double(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    init(_ value: some Encodable) throws { self = try JSON.decoder.decode(JSONValue.self, from: JSON.encoder.encode(value)) }

    /// Lista em que cada item tem `id`. Nela, o caminho usa o `id` e não a posição.
    var keyed: [(id: String, value: JSONValue)]? {
        guard case .array(let list) = self else { return nil }
        var out: [(String, JSONValue)] = []
        for x in list {
            guard case .object(let o) = x, case .string(let id)? = o["id"] else { return nil }
            out.append((id, x))
        }
        return out
    }
}

/// Só os campos que mudaram. O servidor aplica na versão mais nova dele, então nada do que este app não conhece se perde.
public struct Patch: Encodable, Equatable, Sendable {
    public struct Step: Encodable, Equatable, Sendable {
        var path: [String]
        /// Vazio, junto com `add`, apaga.
        var value: JSONValue?
        var add: JSONValue?
    }

    public private(set) var steps: [Step] = []
    public var isEmpty: Bool { steps.isEmpty }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(steps)
    }

    public init(from a: AppData, to b: AppData) throws {
        try list("incomes", a.incomes, b.incomes)
        try list("bills", a.bills, b.bills)
        try list("cards", a.cards, b.cards)
        try list("transactions", a.transactions, b.transactions)
        try list("rules", a.rules, b.rules)
        try list("accounts", a.accounts, b.accounts)
        try list("items", a.items, b.items)
        try list("notices", a.notices, b.notices)
        if a.settings != b.settings { compare(["settings"], try JSONValue(a.settings), try JSONValue(b.settings)) }
        if a.limits != b.limits { compare(["limits"], try JSONValue(a.limits), try JSONValue(b.limits)) }
        if a.plans != b.plans { compare(["plans"], try JSONValue(a.plans), try JSONValue(b.plans)) }
        if a.forecasts != b.forecasts { compare(["forecasts"], try JSONValue(a.forecasts), try JSONValue(b.forecasts)) }
        if a.partner != b.partner { compare(["partner"], try a.partner.map { try JSONValue($0) }, try b.partner.map { try JSONValue($0) }) }
    }

    private mutating func list<T: Codable & Equatable & Identifiable>(_ name: String, _ a: [T], _ b: [T]) throws where T.ID == String {
        guard a != b else { return }
        let old = Dictionary(a.map { ($0.id, $0) }) { x, _ in x }, kept = Set(b.map(\.id))
        for x in a where !kept.contains(x.id) { steps.append(Step(path: [name, x.id])) }
        for x in b {
            guard let y = old[x.id] else { steps.append(Step(path: [name], add: try JSONValue(x))); continue }
            if x != y { compare([name, x.id], try JSONValue(y), try JSONValue(x)) }
        }
    }

    private mutating func compare(_ path: [String], _ a: JSONValue?, _ b: JSONValue?) {
        guard a != b else { return }
        guard let b else { return steps.append(Step(path: path)) }
        if case .object(let x)? = a, case .object(let y) = b {
            for k in Set(x.keys).union(y.keys).sorted() { compare(path + [k], x[k], y[k]) }
        } else if let x = a?.keyed, let y = b.keyed, !x.isEmpty {
            let old = Dictionary(x.map { ($0.id, $0.value) }) { p, _ in p }, kept = Set(y.map(\.id))
            for p in x where !kept.contains(p.id) { steps.append(Step(path: path + [p.id])) }
            for p in y {
                if let q = old[p.id] { compare(path + [p.id], q, p.value) } else { steps.append(Step(path: path, add: p.value)) }
            }
        } else {
            steps.append(Step(path: path, value: b))
        }
    }
}
