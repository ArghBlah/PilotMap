import SwiftUI
import PilotMapCore

@main
struct PilotMapMobileApp: App {
    @State private var store = MobileLibraryStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MobileLibraryView(store: store)
                .onOpenURL { url in
                    store.handleDeepLink(url)
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        store.handleBecomeActive()
                    case .background:
                        store.handleEnterBackground()
                    default:
                        break
                    }
                }
        }
    }
}
