import SwiftUI

@main
struct KyoClientApp: App {
    @State private var store = VPNStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .task {
                    await store.bootstrap()
                }
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
        }
    }
}
