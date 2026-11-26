import SwiftUI

@main
struct RokidScreenApp: App {
    var body: some Scene {
        MenuBarExtra("Rokid", systemImage: "visionpro") {
            Button("Beenden") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
