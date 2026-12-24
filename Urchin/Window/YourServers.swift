import SwiftUI

/// Edits save as they're typed.
struct YourServers: View {
    static let id = "your-servers"

    let ports: Ports
    @Binding var selected: SavedServer.ID?

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(ports.saved, selection: $selected) { server in
                    Text(server.name)
                        .lineLimit(1)
                        .listRowSeparator(.hidden)
                        .contextMenu { Button("Duplicate") { duplicate(server) } }
                }
                .scrollContentBackground(.hidden)
                Divider()
                HStack(spacing: Theme.buttonGap) {
                    IconButton(symbol: "plus", label: "Add a Server", action: add)
                    IconButton(symbol: "minus", label: "Remove from List") { selected.map(ports.remove) }
                        .disabled(selected == nil)
                    Spacer()
                }
                .padding(Theme.panelPadding)
            }
            .frame(width: Theme.windowListWidth)
            Divider()
            if let server = ports.saved.first(where: { $0.id == selected }) {
                ServerForm(ports: ports, server: Binding(get: { server }, set: { ports.update($0) }))
                    .id(server.id)
            } else if ports.saved.isEmpty {
                ContentUnavailableView {
                    Text("No servers yet")
                } description: {
                    Text("Add a project, and start it from the menu bar.")
                } actions: {
                    Button("Add a Folder…", action: add)
                }
            } else {
                Spacer()
            }
        }
        .frame(width: Theme.windowWidth, height: Theme.windowHeight)
        // Not while a name's being typed, which would move its row with every letter.
        .onChange(of: selected) { ports.sortSaved() }
        // Gives the keyboard back to the app the user was in.
        .onDisappear { NSApp.hide(nil) }
    }

    private func add() {
        Task {
            if let id = ports.add(await chooseFolders()) { selected = id }
        }
    }

    private func duplicate(_ server: SavedServer) {
        var copy = server
        copy.id = UUID()
        copy.name += " copy"
        ports.saved.append(copy)
        selected = copy.id
    }
}

private struct ServerForm: View {
    let ports: Ports
    @Binding var server: SavedServer

    var body: some View {
        VStack {
            Form {
                TextField("Name", text: $server.name)
                LabeledContent("Folder") {
                    Text((server.folder as NSString).abbreviatingWithTildeInPath)
                        .truncationMode(.middle)
                        .lineLimit(1)
                    Spacer()
                    Button("Change…", action: changeFolder)
                }
                LabeledContent("Command") {
                    TextField("Command", text: $server.command, prompt: Text("What you’d type in Terminal"))
                        .labelsHidden()
                        .font(Theme.mono())
                    let commands = SavedServer.commands(in: server.folder)
                    if !commands.isEmpty {
                        Menu("Scripts") {
                            ForEach(commands, id: \.self) { command in
                                Button(command) { server.command = command }
                            }
                        }
                        .fixedSize()
                    }
                }
            }
            Spacer()
            Divider()
            status
        }
        .padding(Theme.windowPadding)
    }

    @ViewBuilder private var status: some View {
        if let row = ports.rows.first(where: { $0.saved?.id == server.id }) {
            let activity = ports.activity[row.id]
            HStack {
                Text(activity?.words ?? row.server.map { "Running on :\($0.port)" } ?? "Not running")
                    .foregroundStyle(activity?.isBusy == false ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                Spacer()
                if activity == .didntStart {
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
    panel.prompt = "Choose"
    panel.message = several ? "Choose a project, or the folder they’re all in." : "Choose the folder it runs in."
    // Plain `activate()` is refused from the panel, and the window opens without the keyboard.
    NSApp.activate(ignoringOtherApps: true)
    return await panel.begin() == .OK ? panel.urls : []
}
