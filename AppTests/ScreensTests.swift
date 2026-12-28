import XCTest

/// Abre cada tela com os dados de exemplo e guarda uma foto. Também passa pelos caminhos principais.
@MainActor
final class ScreensTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fotos"] + args
        app.launch()
        return app
    }

    private func photo(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testFotos() {
        let screens = ["hoje", "extrato", "contas", "mes", "mes-que-vem", "conferir", "preparar", "conselhos", "comprar", "entradas", "parceiro",
                       "cartoes", "cartao", "limites", "ajustes", "avisos", "bancos", "conectar", "web", "pagar", "assinaturas", "fontes"]
        for s in screens {
            let app = launch(["-tela", s])
            XCTAssert(app.wait(for: .runningForeground, timeout: 20), s)
            Thread.sleep(forTimeInterval: 2)
            photo(app, s)
            if ["hoje", "contas", "mes", "ajustes", "cartao", "parceiro", "preparar", "avisos", "assinaturas"].contains(s) {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 0.8)
                photo(app, s + "-2")
            }
        }
    }

    func testOnboarding() {
        for n in 0...6 {
            let app = launch(["-novo", "-passo", "\(n)"])
            Thread.sleep(forTimeInterval: 2.5)
            photo(app, "inicio-\(n)")
        }
    }

    /// O modo das fotos não grava nada. Aqui o app lembra que está no exemplo, e tem que abrir de novo.
    func testGravaEAbreDeNovo() {
        let app = XCUIApplication()
        app.launch()
        let demo = app.buttons["Ver com dados de exemplo"]
        if demo.waitForExistence(timeout: 10) { demo.tap() }
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(app.state, .runningForeground)
        app.terminate()
        app.launch()
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testConferirTudo() {
        let app = launch(["-tela", "conferir"])
        let end = app.staticTexts["Tudo bate com o banco"]
        for _ in 0..<12 where !end.exists {
            let options = ["Gasto da casa", "Sim, só passou por mim", "É renda", "Pix pra pessoas", "Compras"]
            if let b = options.lazy.map({ app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", $0)).firstMatch }).first(where: { $0.exists && $0.isHittable }) { b.tap() }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssert(end.waitForExistence(timeout: 3))
        photo(app, "conferir-fim")
    }

    func testPossoComprar() {
        let app = launch(["-tela", "comprar"])
        for k in ["9", "0", "0", "00"] { app.buttons[k].tap() }
        Thread.sleep(forTimeInterval: 1)
        photo(app, "comprar-900")
        // Quem faz a conta é o servidor, e o exemplo não tem um.
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "No exemplo eu não faço essa conta")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Digite o valor"].exists)
    }

    func testPrepararAteOFim() {
        let app = launch(["-tela", "preparar"])
        for n in 1...4 {
            app.buttons["Continuar"].tap()
            Thread.sleep(forTimeInterval: 1)
            photo(app, "preparar-passo-\(n + 1)")
        }
        app.buttons["Fechar o plano"].tap()
        XCTAssert(app.buttons["Mudar o plano"].waitForExistence(timeout: 5))
        photo(app, "preparar-fim")
    }

    func testDesfazerGasto() {
        let app = launch(["-tela", "extrato"])
        app.buttons["Gasto em dinheiro"].firstMatch.tap()
        XCTAssert(app.buttons["Salvar"].waitForExistence(timeout: 5))
        for k in ["2", "5", "00"] { app.buttons[k].tap() }
        photo(app, "dinheiro")
        app.buttons["Salvar"].tap()
        let undo = app.buttons["Desfazer"]
        XCTAssert(undo.waitForExistence(timeout: 4))
        photo(app, "desfazer")
        undo.tap()
    }
}
