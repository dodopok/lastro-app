import LocalAuthentication
import Observation

/// Face ID ao abrir. Sem Face ID, vale o código do iPhone.
@MainActor
@Observable
final class Lock {
    private(set) var open = false
    private var asking = false

    func close() { if !asking { open = false } }

    func unlock() async {
        guard !open, !asking else { return }
        asking = true
        defer { asking = false }
        let c = LAContext()
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            // iPhone sem código não tem como pedir nada.
            open = true
            return
        }
        open = (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Ver seus valores no Lastro")) ?? false
    }

    static func confirm(_ reason: String) async -> Bool {
        let c = LAContext()
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return true }
        return (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
