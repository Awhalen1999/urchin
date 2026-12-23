import SwiftUI

@main
struct UrchinApp: App {
    @State private var ports: Ports
    /// The count while the panel's open. A count that changes width moves the panel under the pointer.
    @State private var heldCount: Int?

    init() {
        let ports = Ports()
        // Unit tests run inside the app: it stays still for them.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            ports.start()
        }
        _ports = State(initialValue: ports)
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(ports: ports)
                .onAppear { heldCount = ports.servers.filter(\.isDev).count }
                .onDisappear { heldCount = nil }
        } label: {
            MenuBarLabel(ports: ports, heldCount: heldCount)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The urchin, with the number of dev servers beside it; with none, the urchin alone.
private struct MenuBarLabel: View {
    let ports: Ports
    let heldCount: Int?

    var body: some View {
        let count = heldCount ?? ports.servers.filter(\.isDev).count
        Image(.menuBarIcon)
        if count > 0 {
            Text("\(count)")
        }
    }
}
