import LocalAuthentication
import Observation

/// Face ID ao abrir. Sem Face ID, vale o código do iPhone.
@MainActor
@Observable
final class Lock {
    private(set) var open = false
    /// O último pedido terminou sem abrir. Só aí a tela mostra o botão.
    private(set) var refused = false
    private var asking = false
    private var left = false

    func close() {
        left = true
        if !asking { open = false }
    }

    /// Pede sozinho ao abrir. Depois de um cancelamento, espera o botão ou uma nova volta ao app.
    func ask() async {
        guard left || !refused else { return }
        await unlock()
    }

    func unlock() async {
        guard !open, !asking else { return }
        asking = true
        left = false
        refused = false
        defer { asking = false }
        let c = LAContext()
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            // iPhone sem código não tem como pedir nada.
            open = true
            return
        }
        open = (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Ver seus valores no Lastro")) ?? false
        refused = !open
    }

    /// Quem acabou de confirmar já pode ver: ligar o Face ID não pede de novo.
    func confirm(_ reason: String) async -> Bool {
        let c = LAContext()
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return true }
        guard (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true else { return false }
        open = true
        return true
    }
}
