import BackgroundTasks
import LastroKit
import SwiftUI
import UIKit

// `Category` e `Transaction` também existem no iOS. Aqui são sempre os do Lastro.
typealias Cat = LastroKit.Category
typealias Tx = LastroKit.Transaction

@main
struct LastroApp: App {
    static let syncTask = "dev.dodopok.lastro.sync"
    @State private var store = AppStore.shared
    @State private var router = Router()
    @State private var lock = Lock()
    @Environment(\.scenePhase) private var phase

    init() { Look.apply() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
                .environment(lock)
                .preferredColorScheme(.light)
                .tint(Tone.petrol)
                .environment(\.locale, Locale(identifier: "pt_BR"))
        }
        .onChange(of: phase) { _, now in
            switch now {
            case .active: store.wake()
            case .background:
                lock.close()
                Self.schedule()
                sendBeforeSleep()
            default: break
            }
        }
        .backgroundTask(.appRefresh(Self.syncTask)) {
            await Self.schedule()
            await AppStore.shared.sync()
            await AppStore.shared.flush()
        }
    }

    /// Uma mudança feita segundos antes de sair do app ainda chega à versão web.
    private func sendBeforeSleep() {
        guard store.server != nil else { return }
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard id != .invalid else { return }
            app.endBackgroundTask(id)
            id = .invalid
        }
        id = app.beginBackgroundTask { end() }
        Task {
            await store.flush()
            end()
        }
    }

    /// O Meu Pluggy atualiza uma vez por dia. Quatro olhadas pegam a novidade no mesmo dia.
    @MainActor
    static func schedule() {
        guard AppStore.shared.hasKeys || AppStore.shared.server != nil else { return }
        let r = BGAppRefreshTaskRequest(identifier: syncTask)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        try? BGTaskScheduler.shared.submit(r)
    }
}
