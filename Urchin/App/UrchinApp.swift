import SwiftUI

@main
struct UrchinApp: App {
    @State private var ports: Ports
    @State private var updater: Updater
    /// The server showing in the Saved Servers window.
    @State private var selected: SavedServer.ID?

    init() {
        // Unit tests run inside the app: it stays still for them.
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let file = isTesting ? nil : URL.applicationSupportDirectory.appending(path: "Urchin/servers.json")
        _ports = State(initialValue: Ports(file: file))
        let updater = Updater()
        // A development build would replace itself with the release.
        #if !DEBUG
        updater.start()
        #endif
        _updater = State(initialValue: updater)
    }

    var body: some Scene {
        MenuBarExtra("Urchin", image: "MenuBarIcon") {
            PanelView(ports: ports, updater: updater, selected: $selected)
        }
        .menuBarExtraStyle(.window)

        Window("Saved Servers", id: SavedServersWindow.id) {
            SavedServersWindow(ports: ports, selected: $selected)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
