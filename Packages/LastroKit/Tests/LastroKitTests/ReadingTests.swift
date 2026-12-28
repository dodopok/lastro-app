import Foundation
import Testing
@testable import LastroKit

/// O arquivo de exemplo do app é uma resposta de verdade do servidor (`web/tools/exemplo.js`). Se ele abre aqui, os dois lados se entendem.
enum Example {
    static let raw: Data = {
        let root = URL(fileURLWithPath: #filePath).pathComponents.dropLast(5).joined(separator: "/")
        return try! Data(contentsOf: URL(fileURLWithPath: "\(root)/App/Resources/exemplo.json"))
    }()
    static let snapshot = try! Snapshot.decode(raw)
    static var engine: Engine { Engine(snapshot.data, reading: snapshot.view) }
}

@Suite struct ReadingTests {
    @Test func opensWhatTheServerSends() {
        let e = Example.engine
        #expect(e.today == Day(2026, 12, 21))
        #expect(e.current.key == "2026-12" && e.next.key == "2027-01")
        #expect(e.withData.last == e.current)
        #expect(e.balances(in: e.current).last == e.balance)
        #expect(!e.lines(in: e.current).isEmpty && !e.advice.isEmpty && !e.questions.isEmpty)
        #expect(!e.advice.contains { $0.kind == .other })
        #expect(e.forecast(e.next).income.cents > 0)
        #expect(e.payday(of: Income(name: "Nova", amount: .zero, rule: .day(12)), in: e.current).day == 12)
        #expect(e.invoice(of: e.data.cards[0])?.purchases.isEmpty == false)
        #expect(!e.reading.reminders.isEmpty)
    }

    @Test func survivesANewerServer() throws {
        var o = try JSONSerialization.jsonObject(with: Example.raw) as! [String: Any]
        var view = o["view"] as! [String: Any], data = o["data"] as! [String: Any]
        view["novidade"] = ["a": 1]
        view["advice"] = [["kind": "inventado", "title": "Novo", "body": "Texto", "impact": 1]]
        view["alerts"] = [["kind": "inventado", "id": "x", "title": "Novo", "body": "Texto"]]
        var list = data["transactions"] as! [[String: Any]]
        list[0]["category"] = "categoria-nova"
        list[0]["question"] = ["perguntaNova": ["x": 1]]
        data["transactions"] = list
        o["view"] = view
        o["data"] = data
        let s = try Snapshot.decode(JSONSerialization.data(withJSONObject: o)), e = Engine(s.data, reading: s.view)
        #expect(e.advice.map(\.kind) == [.other])
        #expect(e.alerts.map(\.kind) == [.other])
        #expect(s.data.transactions[0].category == .compras && s.data.transactions[0].question == nil)
    }

    @Test func showsAMarkBeforeTheServerAnswers() {
        let e = Example.engine, c = e.next, b = e.bills(in: c)[0], i = e.data.bills.firstIndex { $0.id == b.id }!
        #expect(e.state(of: b, in: c) == .open)
        var d = e.data
        d.bills[i].marks[c.key] = .paid
        #expect(e.with(d).state(of: d.bills[i], in: c) == .paid(e.amount(of: b, in: c), nil))
        #expect(!e.with(d).open(in: c).contains { $0.id == b.id })
    }

    /// O exemplo com uma conta na vez de pagar, no mês atual.
    private func paying(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> Engine {
        var o = try JSONSerialization.jsonObject(with: Example.raw) as! [String: Any], view = o["view"] as! [String: Any]
        let e = Example.engine, b = e.open(in: e.next)[0]
        view["pay"] = ["now": [["bill": b.id, "month": e.next.key, "amount": 5000, "note": "Pix", "ready": true, "waits": false, "kind": "chave", "code": "000201", "withAmount": true]],
                       "waiting": [], "soon": [], "later": [], "paid": [], "loose": 2]
        change(&view)
        o["view"] = view
        let s = try Snapshot.decode(JSONSerialization.data(withJSONObject: o))
        return Engine(s.data, reading: s.view)
    }

    @Test func payListLeavesWhenMarked() throws {
        let e = try paying(), x = e.payNow[0]
        #expect(x.code == "000201" && x.withAmount && !x.isBoleto && x.amount == Money(cents: 5000))
        #expect(e.looseInvoices == 2)
        var d = e.data
        d.bills[d.bills.firstIndex { $0.id == x.bill.id }!].marks[x.cycle.key] = .paid
        #expect(e.with(d).payNow.isEmpty)
    }

    @Test func opensAReadingWithoutThePayList() throws {
        let e = try paying { $0["pay"] = nil }
        #expect(e.payNow.isEmpty && e.settled.isEmpty && e.looseInvoices == 0)
    }

    @Test func exampleHasThePayList() {
        let e = Example.engine
        #expect(!e.paySoon.isEmpty && !e.settled.isEmpty)
        #expect(e.payment(for: e.paySoon[0].bill)?.id == e.paySoon[0].id || e.pending(e.paySoon[0].bill) != e.next)
    }

    @Test func readsTheHomeAndTheCalendar() throws {
        let e = Example.engine, o = try #require(e.outlook), s = try #require(e.subscriptions), m = s.months[s.now]
        #expect(o.days[o.now].day == e.today && o.days[o.now].balance == e.balance && o.whatIf.count == 3)
        #expect(e.rhythm?.lines.isEmpty == false && e.week.count == 7 && e.week[0].day == e.today)
        #expect(m.key == "2026-12" && m.items.allSatisfy { s[$0.sub] != nil } && m.byDay[24]?.first?.sub == "netflix")
        #expect(s["netflix"]?.price(Money(cents: 4490)) == "R$ 44,90")
        #expect(e.today.near(e.today) == "Hoje, dia 21" && e.today.adding(days: 3).near(e.today) == "Quinta, dia 24")
    }

    @Test func opensAReadingWithoutTheHome() throws {
        let e = try paying { v in for k in ["outlook", "rhythm", "week", "subs"] { v[k] = nil } }
        #expect(e.outlook == nil && e.rhythm == nil && e.week.isEmpty && e.subscriptions == nil)
    }

    @Test func bookRequest() throws {
        let o = try JSONSerialization.jsonObject(with: JSON.encoder.encode(BookChange.add("Netflix", Money(cents: 4490), day: 9))) as! [String: Any]
        #expect(o["acao"] as? String == "anotar" && o["nome"] as? String == "Netflix" && o["valor"] as? Int == 4490 && o["dia"] as? Int == 9 && o["id"] == nil)
    }

    @Test func payRequest() throws {
        let raw = try JSON.encoder.encode(ChangeRequest(action: .pay(billId: "luz", month: "2026-12", amount: Money(cents: 14050), day: Day(2026, 12, 29))))
        let o = try JSONSerialization.jsonObject(with: raw) as! [String: Any], args = o["args"] as! [String: Any]
        #expect(o["action"] as? String == "pagar")
        #expect(args["billId"] as? String == "luz" && args["month"] as? String == "2026-12" && args["amount"] as? Int == 14050 && args["day"] as? String == "2026-12-29")
    }

    @Test func answeredQuestionLeavesTheQueue() {
        let e = Example.engine, i = e.data.transactions.firstIndex { $0.id == e.questions[0].id }!
        var d = e.data
        d.transactions[i].question = nil
        d.transactions[i].edited = true
        #expect(e.with(d).questions.count == e.questions.count - 1)
    }

    @Test func blankHasTwoMonths() {
        let e = Engine(blank: Day(2026, 12, 21))
        #expect(e.current.contains(e.today) && e.next.start == Day(2027, 1, 1))
        #expect(e.safe.perDay == .zero && e.questions.isEmpty)
    }

    /// Respostas de verdade guardadas numa pasta, para conferir antes de publicar: LEITURAS=/pasta swift test
    @Test func opensEverySavedReading() throws {
        guard let folder = ProcessInfo.processInfo.environment["LEITURAS"] else { return }
        for f in try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil) {
            let s = try Snapshot.decode(Data(contentsOf: f)), e = Engine(s.data, reading: s.view)
            #expect(!e.advice.contains { $0.kind == .other } && !e.alerts.contains { $0.kind == .other })
        }
    }
}

@Suite struct PatchTests {
    private func json(_ p: Patch) throws -> String {
        let e = JSON.encoder
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try e.encode(p), as: UTF8.self)
    }

    @Test func onlyWhatChanged() throws {
        let a = Example.snapshot.data
        var b = a
        #expect(try Patch(from: a, to: b).isEmpty)
        b.bills[0].amount = Money(cents: 5)
        b.bills[0].marks["2027-01"] = .paid
        #expect(try json(Patch(from: a, to: b)) == #"[{"path":["bills","aluguel","amount"],"value":5},{"path":["bills","aluguel","marks","2027-01"],"value":"paid"}]"#)
    }

    @Test func addsAndRemoves() throws {
        var a = AppData(), b = AppData()
        a.rules = [Rule(id: "r", pattern: "X", category: .compras, text: "X")]
        b.cards = [Card(id: "c", name: "Roxo")]
        a.settings.limitsFrom = Day(2027, 1, 1)
        a.partner = Partner(name: "Bia")
        #expect(try json(Patch(from: a, to: b)) == #"[{"add":{"id":"c","matchers":[],"name":"Roxo"},"path":["cards"]},{"path":["rules","r"]},{"path":["settings","limitsFrom"]},{"path":["partner"]}]"#)
    }
}

@Suite struct LedgerTests {
    private func start() -> Ledger {
        var d = AppData()
        d.bills = [Bill(id: "luz", name: "Luz", category: .casa, amount: Money(cents: 100))]
        return Ledger(d)
    }

    private func change(_ l: inout Ledger) throws -> ([Int], ChangeRequest) {
        guard case .change(let ids, let r)? = try l.next() else { throw CancellationError() }
        return (ids, r)
    }

    @Test func plainEditsGoTogetherAndUndoableOnesAlone() throws {
        var l = start()
        l.add { $0.settings.name = "A" }
        l.add { $0.limits["mercado"] = Money(cents: 1) }
        l.add(alone: true) { $0.bills[0].amount = Money(cents: 2) }
        let (ids, r) = try change(&l)
        #expect(ids == [1, 2] && r.patch?.steps.count == 2 && r.action == nil)
        #expect(l.shown.bills[0].amount.cents == 2)

        // Outra mudança chega do servidor no meio, e a que falta continua por cima.
        var server = l.confirmed
        server.settings.name = "A"
        server.bills[0].name = "Energia"
        l.accept(ids, data: server, before: 4, after: 5)
        #expect(l.shown.bills[0].name == "Energia" && l.shown.bills[0].amount.cents == 2)
        let (next, last) = try change(&l)
        #expect(next == [3] && last.patch?.steps == [.init(path: ["bills", "luz", "amount"], value: .int(2))])
    }

    @Test func anEditThatChangesNothingIsNotSent() throws {
        var l = start()
        l.add { _ in }
        let none = try l.next() == nil
        #expect(none && l.steps.isEmpty)
    }

    @Test func actionsSendOnlyTheActionButClaimSendsBoth() throws {
        var l = start()
        l.add(action: .answer(.init(id: "t", category: .lazer))) { $0.settings.name = "prévia" }
        #expect(try change(&l).1.patch == nil)
        l.drop()
        l.add(action: .claim(incomeId: "i")) { $0.incomes.append(Income(id: "i", name: "Novo", amount: .zero, rule: .day(1))) }
        let r = try change(&l).1, sent = String(decoding: try JSON.encoder.encode(r), as: UTF8.self)
        #expect(r.patch?.steps.count == 1)
        #expect(sent.contains(#""action":"reconhecer""#) && sent.contains(#""patch":["#))
    }

    @Test func undoWaitsForTheChange() throws {
        var l = start()
        let before = l.shown, id = l.add(alone: true) { $0.bills = [] }
        l.undo(id, showing: before)
        #expect(l.shown == before)
        #expect(try change(&l).0 == [id])
        l.accept([id], data: AppData(), before: 7, after: 8)
        #expect(l.shown == before)
        guard case .undo(let u, 7, 8)? = try l.next() else { Issue.record("sem desfazer"); return }
        l.accept([u], data: before, before: 8, after: 9)
        #expect(l.steps.isEmpty && l.shown == before)
    }

    @Test func withoutInternetItGoesBack() throws {
        var l = start()
        l.add { $0.bills = [] }
        l.drop()
        let none = try l.next() == nil
        #expect(none && l.shown.bills.count == 1)
    }
}

@Suite struct NoticeBoxTests {
    @Test func keepsUntilRemoved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let box = NoticeBox(folder: folder)
        #expect(box.waiting.isEmpty)
        let late = PendingNotice(amount: "R$ 10,00", shop: "Padaria", card: nil, at: Date(timeIntervalSince1970: 2_000))
        let early = PendingNotice(title: "Compra", text: "R$ 5,00 em X", at: Date(timeIntervalSince1970: 1_000))
        try box.put(late)
        try box.put(early)
        // Outro processo, a mesma pasta.
        #expect(NoticeBox(folder: folder).waiting == [early, late])
        box.remove(early.id)
        #expect(box.waiting == [late])
    }
}
