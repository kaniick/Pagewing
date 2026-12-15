import SwiftUI
import PagewingCore

@main
struct PagewingApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: AppModel

    init() {
        FontRegistry.registerBundledFonts()
        _model = State(initialValue: DemoMode.screen != nil ? DemoMode.makeModel() : AppModel(sync: true))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let screen = DemoMode.screen {
                    DemoRootView(screen: screen)
                } else {
                    RootView()
                }
            }
            .environment(model)
            .task { model.sync.start() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { model.sync.appBecameActive() }
            }
        }
    }
}
