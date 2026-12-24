import SwiftUI

/// The window that opens from the menu bar. It has the system's own background; Urchin never draws one.
struct PanelView: View {
    let ports: Ports
    let updater: Updater
    @Binding var selected: SavedServer.ID?

    /// Keeps the name 1.0 saved it under.
    @AppStorage("showAllPorts") private var showOthers = false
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
        let saved = rows.filter { $0.isDev && !ports.running.contains($0.id) }
        let others = rows.filter { !$0.isDev }
        let sections = [running, saved, others].map { $0.map(\.id) }
        VStack(spacing: 0) {
            header("Running") {
                MoreMenu(updater: updater) { edit(selected) }
                    .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                    .overlay(alignment: .topTrailing) {
                        if updater.newVersion != nil {
                            Circle().fill(.tint).frame(width: Theme.badge, height: Theme.badge)
                                .padding(Theme.badgeInset)
                                .allowsHitTesting(false)
                                .accessibilityLabel("Update available")
                        }
                    }
            }
            .frame(height: Theme.headerHeight)

            list(running, saved, others)

            Divider()
                .padding(.horizontal, Theme.headerInset)
                .padding(.vertical, Theme.dividerSpacing)
            HStack {
                Text("Show other ports")
                Spacer()
                if !showOthers, !others.isEmpty {
                    Text("\(others.count)")
                        .foregroundStyle(.secondary)
                }
                Toggle("Show other ports", isOn: $showOthers)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
            .frame(height: Theme.toggleHeight)
            .padding(.horizontal, Theme.headerInset)
        }
        .padding(Theme.panelPadding)
        .frame(width: Theme.panelWidth)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            isFocused = true
            // What changed since last time is already in place.
            withTransaction(\.disablesAnimations, true) { ports.opened() }
        }
        .onDisappear {
            ports.clearFailures()
            ports.closed()
        }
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

    private func list(_ running: [Row], _ saved: [Row], _ others: [Row]) -> some View {
        ScrollViewReader { list in
            ScrollView {
                VStack(spacing: 0) {
                    if running.isEmpty, ports.saved.isEmpty {
                        NothingRunning(add: addFolders)
                    } else {
                        if running.isEmpty { note("Nothing running") }
                        ForEach(running) { row($0) }
                        header("Saved") {
                            IconButton(symbol: "plus", label: "Add Server", action: addFolders)
                        }
                        .frame(height: Theme.sectionHeight)
                        if ports.saved.isEmpty {
                            note("No saved servers")
                        } else if saved.isEmpty {
                            note("All running")
                        }
                        ForEach(saved) { row($0, isCompact: true) }
                    }
                    if showOthers, !others.isEmpty {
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
            .onChange(of: showOthers) { list.scrollTo("Other ports", anchor: .top) }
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

    /// Opens the window on this one, or else on the first.
    private func edit(_ id: SavedServer.ID?) {
        dismiss()
        selected = ports.saved.contains { $0.id == id } ? id : ports.saved.first?.id
        openWindow(id: SavedServersWindow.id)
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
            Text("Dev servers on this Mac show up here.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Add Server…", action: add)
                .padding(.top, Theme.emptySpacing)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: Theme.emptyHeight)
    }
}
