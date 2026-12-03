import SwiftUI
import PagewingCore

@main
struct PagewingApp: App {
    @State private var model = AppModel()

    init() {
        FontRegistry.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}
