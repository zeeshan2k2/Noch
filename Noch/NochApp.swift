import SwiftUI

@main
struct NochApp: App {
    @NSApplicationDelegateAdaptor(AppCoordinator.self) private var coordinator
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Noch Settings…") { coordinator.showControls() }
                        .keyboardShortcut(",", modifiers: .command)
                }
            }
    }
}
