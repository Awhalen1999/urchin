import SwiftUI

@main
struct UrchinApp: App {
    @State private var ports: Ports
    @State private var updater: Updater
    /// The count while the panel's open. A count that changes width moves the panel under the pointer.
    @State private var heldCount: Int?
    /// The server showing in the Saved Servers window.
    @State private var selected: SavedServer.ID?

    init() {
        // Unit tests run inside the app: it stays still for them.
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let ports = Ports(file: isTesting ? nil : .applicationSupportDirectory.appending(path: "Urchin/servers.json"))
        if !isTesting { ports.watch() }
        _ports = State(initialValue: ports)
        let updater = Updater()
        // A development build would replace itself with the release.
        #if !DEBUG
        updater.start()
        #endif
        _updater = State(initialValue: updater)
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(ports: ports, updater: updater, selected: $selected)
                .onAppear { heldCount = ports.running.count }
                .onDisappear { heldCount = nil }
        } label: {
            MenuBarLabel(ports: ports, heldCount: heldCount)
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

/// The urchin, with the number of dev servers beside it; with none, the urchin alone.
private struct MenuBarLabel: View {
    let ports: Ports
    let heldCount: Int?

    var body: some View {
        let count = heldCount ?? ports.running.count
        Image(.menuBarIcon)
        if count > 0 {
            Text("\(count)")
        }
    }
}
