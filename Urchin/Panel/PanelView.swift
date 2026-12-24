import SwiftUI

/// The window that opens from the menu bar. It has the system's own background; Urchin never draws one.
struct PanelView: View {
    let ports: Ports
    let updater: Updater
    @Binding var selected: SavedServer.ID?

    @AppStorage("showAllPorts") private var showAll = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    /// Held from the moment it opens, so Escape closes it like a menu.
    @FocusState private var isFocused: Bool
    /// What wasn't running when the panel opened. It stays in Your servers until the panel closes, so
    /// starting one never moves its row.
    @State private var ready: Set<Row.ID> = []
    @State private var hovered: Row.ID?
    /// Where the pointer was when the rows last changed. Hover waits for it to move, so a row
    /// sliding up under a resting pointer never puts Stop under it.
    @State private var restingPointer: CGPoint?

    var body: some View {
        let rows = ports.rows
        let others = rows.filter { !$0.isDev }
        VStack(spacing: 0) {
            header("Running") {
                MoreMenu(updater: updater)
                    .frame(width: Theme.buttonSize, height: Theme.buttonSize)
            }
            .frame(height: Theme.headerHeight)

            list(rows, others)

            Divider()
                .padding(.horizontal, Theme.headerInset)
                .padding(.vertical, Theme.dividerSpacing)
            HStack {
                Text("Show all ports")
                Spacer()
                if !showAll, !others.isEmpty {
                    Text("\(others.count) more")
                        .foregroundStyle(.secondary)
                }
                Toggle("Show all ports", isOn: $showAll)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
            .frame(height: Theme.toggleHeight)
            .padding(.horizontal, Theme.headerInset)

            if let version = updater.newVersion {
                HStack {
                    Text("Urchin \(version) is available")
                    Spacer()
                    Button("Update…") {
                        dismiss()
                        updater.check()
                    }
                    .controlSize(.small)
                }
                .frame(height: Theme.toggleHeight)
                .padding(.horizontal, Theme.headerInset)
            }
        }
        .padding(Theme.panelPadding)
        .frame(width: Theme.panelWidth)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            isFocused = true
            ready = Set(ports.rows.filter { $0.server == nil }.map(\.id))
        }
        .onExitCommand { dismiss() }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: rows.map(\.id))
        .onChange(of: rows.map(\.id)) {
            hovered = nil
            restingPointer = NSEvent.mouseLocation
        }
    }

    private func list(_ rows: [Row], _ others: [Row]) -> some View {
        let running = rows.filter { $0.isDev && !ready.contains($0.id) }
        let yours = rows.filter { ready.contains($0.id) }
        return ScrollViewReader { list in
            ScrollView {
                VStack(spacing: 0) {
                    if running.isEmpty, ports.saved.isEmpty {
                        NothingRunning(add: addFolders)
                    } else {
                        // Rows hold their section while the panel is open, so a note can stop being true.
                        // It goes, and its space stays.
                        if running.isEmpty {
                            note(yours.contains { $0.server != nil } ? "" : "Nothing running")
                        }
                        ForEach(running) { row($0) }
                        header("Your servers") {
                            IconButton(symbol: "plus", label: "Add a Server", action: addFolders)
                        }
                        .frame(height: Theme.sectionHeight)
                        if ports.saved.isEmpty {
                            note("Add a project to start it from here.")
                        } else if yours.isEmpty {
                            note(running.contains { $0.server == nil } ? "" : "All running")
                        }
                        ForEach(yours) { row($0, isCompact: true) }
                    }
                    if showAll, !others.isEmpty {
                        header("Other ports") {}
                            .frame(height: Theme.sectionHeight)
                            .id("Other ports")
                        ForEach(others) { row($0) }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: Theme.listHeight)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: showAll) { list.scrollTo("Other ports", anchor: .top) }
        }
    }

    private func header(_ title: String, @ViewBuilder button: () -> some View) -> some View {
        HStack {
            Text(title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            button()
        }
        .padding(.leading, Theme.headerInset)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, Theme.rowLeading + Theme.statusWidth + Theme.rowSpacing)
            .frame(height: Theme.savedRowHeight)
    }

    private func row(_ row: Row, isCompact: Bool = false) -> some View {
        ServerRow(row: row, ports: ports, isCompact: isCompact, isHovered: hovered == row.id, onHover: { inside in
            if inside {
                if let resting = restingPointer {
                    guard NSEvent.mouseLocation != resting else { return }
                    restingPointer = nil
                }
                if hovered != row.id { hovered = row.id }
            } else if hovered == row.id {
                hovered = nil
            }
        }, edit: edit)
        .transition(.opacity)
    }

    private func edit(_ id: SavedServer.ID) {
        dismiss()
        selected = id
        openWindow(id: YourServers.id)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func addFolders() {
        dismiss()
        Task {
            if let id = ports.add(await chooseFolders()) { edit(id) }
        }
    }
}

private struct NothingRunning: View {
    let add: () -> Void

    var body: some View {
        VStack(spacing: Theme.emptySpacing) {
            Image(.menuBarIcon)
                .resizable()
                .frame(width: Theme.emptyGlyph, height: Theme.emptyGlyph)
                .foregroundStyle(.tertiary)
            Text("Nothing running")
                .fontWeight(.semibold)
            Text("Dev servers show up here, whoever starts them.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Add Your Servers…", action: add)
                .padding(.top, Theme.emptySpacing)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: Theme.emptyHeight)
    }
}
