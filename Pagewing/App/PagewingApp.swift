import SwiftUI
import PagewingCore

@main
struct PagewingApp: App {
    @State private var model: AppModel

    init() {
        FontRegistry.registerBundledFonts()
        _model = State(initialValue: DemoMode.screen != nil ? DemoMode.makeModel() : AppModel())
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
        }
    }
}
