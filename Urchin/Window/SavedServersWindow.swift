import SwiftUI

/// Edits save as they're typed.
struct SavedServersWindow: View {
    static let id = "saved-servers"

    let ports: Ports
    @Binding var selected: SavedServer.ID?

    var body: some View {
        NavigationSplitView {
            List(ports.saved, selection: $selected) { server in
                Text(server.name)
                    .contextMenu {
                        Button("Duplicate") { selected = ports.duplicate(server) }
                        Button("Remove…") { remove(server) }
                    }
            }
            .onDeleteCommand { shown.map(remove) }
            .toolbar(removing: .sidebarToggle)
            .toolbar {
                Button("Add Server", systemImage: "plus", action: add)
                Button("Remove Server", systemImage: "minus") { shown.map(remove) }
                    .disabled(shown == nil)
            }
            .navigationSplitViewColumnWidth(Theme.windowListWidth)
        } detail: {
            if let shown {
                ServerForm(ports: ports, server: binding(to: shown))
                    .id(shown.id)
            } else if ports.saved.isEmpty {
                ContentUnavailableView {
                    Text("No saved servers")
                } description: {
                    Text("Add a project folder to start its server from the menu bar.")
                } actions: {
                    Button("Add Server…", action: add)
                }
            }
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .frame(width: Theme.windowWidth, height: Theme.windowHeight)
        // Not while a name's being typed, which would move its row with every letter.
        .onChange(of: selected) { ports.sortSaved() }
        .onAppear { ports.opened() }
        .onDisappear {
            ports.closed()
            // Gives the keyboard back to the app the user was in.
            NSApp.hide(nil)
        }
    }

    private var shown: SavedServer? { ports.saved.first { $0.id == selected } }

    /// Read afresh each time: a field writes back more than once, and an older copy would undo the last edit.
    private func binding(to server: SavedServer) -> Binding<SavedServer> {
        Binding(get: { ports.saved.first { $0.id == server.id } ?? server }, set: ports.update)
    }

    private func add() {
        Task {
            if let id = ports.add(await chooseFolders()) { selected = id }
        }
    }

    /// The next one shows in its place.
    private func remove(_ server: SavedServer) {
        guard confirmRemoval(of: server), let index = ports.saved.firstIndex(of: server) else { return }
        ports.remove(server.id)
        if selected == server.id { selected = ports.saved.dropFirst(index).first?.id ?? ports.saved.last?.id }
    }
}

private struct ServerForm: View {
    let ports: Ports
    @Binding var server: SavedServer

    @State private var problem: String?

    var body: some View {
        let row = ports.rows.first { $0.saved?.id == server.id }
        Form {
            Section {
                TextField("Name", text: $server.name)
                LabeledContent("Folder") {
                    Text((server.folder as NSString).abbreviatingWithTildeInPath)
                        .truncationMode(.middle)
                        .lineLimit(1)
                    Button("Change…", action: changeFolder)
                }
                TextField(text: $server.command, prompt: Text("e.g. npm run dev")) {
                    Text("Command").font(.body)
                }
                .font(Theme.mono())
                .textInputSuggestions {
                    ForEach(suggestions, id: \.self) { Text($0).textInputCompletion($0) }
                }
            } footer: {
                HStack {
                    row.map(status)
                    Spacer()
                    Text("Saved automatically")
                }
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarSpacer(.flexible)
            ToolbarItemGroup { row.map(buttons) }
        }
        .task(id: [server.folder, server.command]) {
            // Not with every letter.
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
            let found = await server.problem()
            if !Task.isCancelled { problem = found }
        }
    }

    /// The others, once it's one of them, or the ones that start with what's typed.
    private var suggestions: [String] {
        let commands = SavedServer.commands(in: server.folder)
        let isOne = commands.contains(server.command)
        return commands.filter { $0 != server.command && (isOne || $0.hasPrefix(server.command)) }
    }

    private func status(of row: Row) -> some View {
        let activity = ports.activity[row.id]
        let running = row.server.map { $0.port.map { "Running on port \(String($0))" } ?? "Running" }
        let isProblem = activity?.isProblem ?? (running == nil && problem != nil)
        return Text(activity?.words ?? running ?? problem ?? "Not running")
            .foregroundStyle(isProblem ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
    }

    @ViewBuilder private func buttons(for row: Row) -> some View {
        let activity = ports.activity[row.id]
        if ports.hasLog(row) {
            Button("Show Log") { ports.showLog(server) }
        }
        if row.server != nil || activity?.isBusy == true {
            Button(activity == .didntStop ? "Force Stop" : "Stop") {
                ports.stop(row, force: activity == .didntStop)
            }
            .disabled(activity?.isStopping == true)
        } else {
            Button("Start") { ports.start(server) }
                .disabled(server.command.isEmpty)
        }
    }

    private func changeFolder() {
        Task {
            if let folder = await chooseFolders(several: false).first { server.folder = folder.path }
        }
    }
}

func chooseFolders(several: Bool = true) async -> [URL] {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = several
    panel.prompt = several ? "Add" : "Choose"
    panel.message = several ? "Choose a project folder, or a folder of projects." : "Choose the folder to run the command in."
    // Plain `activate()` is refused from the panel, and the window opens without the keyboard.
    NSApp.activate(ignoringOtherApps: true)
    return await panel.begin() == .OK ? panel.urls : []
}

/// Asks first, until the user says not to.
func confirmRemoval(of server: SavedServer) -> Bool {
    let key = "removesWithoutAsking"
    if UserDefaults.standard.bool(forKey: key) { return true }
    let alert = NSAlert()
    alert.messageText = "Remove “\(server.name)”?"
    alert.informativeText = "This only removes it from Urchin. No files are deleted."
    alert.addButton(withTitle: "Remove").hasDestructiveAction = true
    alert.addButton(withTitle: "Cancel")
    alert.showsSuppressionButton = true
    alert.suppressionButton?.title = "Don’t ask again"
    let hasWindow = NSApp.windows.contains { $0.isVisible && $0.canBecomeMain }
    NSApp.activate(ignoringOtherApps: true)
    let isConfirmed = alert.runModal() == .alertFirstButtonReturn
    if isConfirmed, alert.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: key) }
    // From the panel, the keyboard goes back to the app the user was in.
    if !hasWindow { NSApp.hide(nil) }
    return isConfirmed
}
