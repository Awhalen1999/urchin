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
    @State private var hovered: Row.ID?
    /// Where the pointer was when the rows last changed. Hover waits for it to move, so a row
    /// sliding up under a resting pointer never puts Stop under it.
    @State private var restingPointer: CGPoint?
    /// What leaves goes at once, so nothing fades over what takes its place.
    private static let arriving = AnyTransition.asymmetric(insertion: .opacity, removal: .opacity.animation(nil))

    var body: some View {
        let rows = ports.rows
        let running = rows.filter { ports.running.contains($0.id) }
        let yours = rows.filter { $0.isDev && !ports.running.contains($0.id) }
        let others = rows.filter { !$0.isDev }
        let sections = [running, yours, others].map { $0.map(\.id) }
        VStack(spacing: 0) {
            header("Running") {
                MoreMenu(updater: updater)
                    .frame(width: Theme.buttonSize, height: Theme.buttonSize)
            }
            .frame(height: Theme.headerHeight)

            list(running, yours, others)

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
        .onAppear { isFocused = true }
        .onDisappear { ports.clearFailures() }
        // A row whose Stop button went as it was clicked never hears the pointer leave.
        .onHover { if !$0 { hovered = nil } }
        .onExitCommand { dismiss() }
        // By count, so adding a running server, which changes its row's id, doesn't blink.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: sections.map(\.count))
        .onChange(of: sections) {
            hovered = nil
            restingPointer = NSEvent.mouseLocation
        }
    }

    private func list(_ running: [Row], _ yours: [Row], _ others: [Row]) -> some View {
        ScrollViewReader { list in
            ScrollView {
                VStack(spacing: 0) {
                    if running.isEmpty, ports.saved.isEmpty {
                        NothingRunning(add: addFolders)
                    } else {
                        if running.isEmpty { note("Nothing running") }
                        ForEach(running) { row($0) }
                        header("Your servers") {
                            IconButton(symbol: "plus", label: "Add a Server", action: addFolders)
                        }
                        .frame(height: Theme.sectionHeight)
                        if ports.saved.isEmpty {
                            note("Add a project to start it from here.")
                        } else if yours.isEmpty {
                            note("All running")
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
            // One flashes each time the panel grows.
            .scrollIndicators(.never)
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
            .transition(Self.arriving)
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
        .transition(Self.arriving)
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
