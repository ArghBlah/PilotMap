import SwiftUI
import UIKit
import AuthenticationServices
import PilotMapCore

@main
struct PilotMapMobileApp: App {
    @State private var store = MobileLibraryStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        DropboxSyncAuth.shared.openExternalURL = { url in
            UIApplication.shared.open(url)
        }
        DropboxSyncAuth.shared.presentationAnchorProvider = {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            if let window = scene?.keyWindow ?? scene?.windows.first {
                return window
            }
            if let scene {
                return UIWindow(windowScene: scene)
            }
            return ASPresentationAnchor()
        }
        DropboxSyncEngine.deviceNameProvider = {
            UIDevice.current.name
        }
    }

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
