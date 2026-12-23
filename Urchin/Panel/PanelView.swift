import SwiftUI

/// The window that opens from the menu bar. It has the system's own background; Urchin never draws one.
struct PanelView: View {
    let ports: Ports

    @AppStorage("showAllPorts") private var showAll = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    /// Held from the moment it opens, so Escape closes it like a menu.
    @FocusState private var isFocused: Bool
    @State private var hovered: Server.ID?
    /// Where the pointer was when the rows last changed. Hover waits for it to move, so a row
    /// sliding up under a resting pointer never puts Stop under it.
    @State private var restingPointer: CGPoint?

    var body: some View {
        let dev = ports.servers.filter(\.isDev)
        let others = showAll ? ports.servers.filter { !$0.isDev } : []
        VStack(spacing: 0) {
            HStack {
                Text("Dev servers")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                MoreMenu()
                    .frame(width: Theme.buttonSize, height: Theme.buttonSize)
            }
            .frame(height: Theme.headerHeight)
            .padding(.leading, Theme.headerInset)

            if dev.isEmpty {
                NothingRunning()
            }
            if !dev.isEmpty || !others.isEmpty {
                list(dev, others)
            }

            Divider()
                .padding(.horizontal, Theme.headerInset)
                .padding(.vertical, Theme.dividerSpacing)
            HStack {
                Text("Show all ports")
                Spacer()
                let more = ports.servers.count - dev.count
                if !showAll, more > 0 {
                    Text("\(more) more")
                        .foregroundStyle(.secondary)
                }
                Toggle("Show all ports", isOn: $showAll)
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
        .onAppear { isFocused = true }
        .onExitCommand { dismiss() }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: ports.servers.map(\.id))
        .onChange(of: ports.servers.map(\.id)) {
            hovered = nil
            restingPointer = NSEvent.mouseLocation
        }
    }

    /// A scroll view takes all the height it's offered, so the list works out its own.
    private func list(_ dev: [Server], _ others: [Server]) -> some View {
        let height = CGFloat(dev.count) * Theme.rowHeight
            + (others.isEmpty ? 0 : Theme.sectionHeight + CGFloat(others.count) * Theme.otherRowHeight)
        let maxHeight = Theme.visibleRows * Theme.rowHeight
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(dev, content: row)
                if !others.isEmpty {
                    Text("Other ports")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Theme.sectionTop)
                        .padding(.leading, Theme.headerInset)
                        .frame(height: Theme.sectionHeight)
                    ForEach(others, content: row)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        // A row fading out still takes its space, which would flash the scroller on a list that fits.
        .scrollIndicators(height > maxHeight ? .automatic : .never)
        .frame(height: min(height, maxHeight))
    }

    private func row(_ server: Server) -> some View {
        ServerRow(server: server, ports: ports, isHovered: hovered == server.id) { inside in
            if inside {
                if let resting = restingPointer {
                    guard NSEvent.mouseLocation != resting else { return }
                    restingPointer = nil
                }
                if hovered != server.id { hovered = server.id }
            } else if hovered == server.id {
                hovered = nil
            }
        }
        .transition(.opacity)
    }
}

private struct NothingRunning: View {
    var body: some View {
        VStack(spacing: Theme.emptySpacing) {
            Image(.menuBarIcon)
                .resizable()
                .frame(width: Theme.emptyGlyph, height: Theme.emptyGlyph)
                .foregroundStyle(.tertiary)
            Text("Nothing running")
                .fontWeight(.semibold)
            Text("Dev servers your agents start show up here.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: Theme.emptyHeight)
    }
}
