import SwiftUI

@main
struct GTA6SubDubApp: App {
    init() {
        AudioSessionManager.configurePlaybackSession()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
