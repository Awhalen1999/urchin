import SwiftUI

/// On hover, its buttons take the port's place, so nothing on the row moves.
struct ServerRow: View {
    let row: Row
    let ports: Ports
    /// One line, as in Saved.
    let isCompact: Bool
    let isHovered: Bool
    let onHover: (Bool) -> Void
    let edit: (SavedServer.ID) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var activity: Ports.Activity? { ports.activity[row.id] }
    private var isBusy: Bool { activity?.isBusy == true }

    var body: some View {
        HStack(spacing: Theme.rowSpacing) {
            if row.isDev {
                status
                    .frame(width: Theme.statusWidth)
            }
            VStack(alignment: .leading, spacing: Theme.textSpacing) {
                Text(row.name)
                    .fontWeight(row.isDev ? .semibold : .regular)
                    .foregroundStyle(row.isDev && !isBusy ? .primary : .secondary)
                    .lineLimit(1)
                if !isCompact { detail }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        // An other port has no status, so its name lines up with the "Other ports" label.
        .padding(.leading, row.isDev ? Theme.rowLeading : Theme.headerInset)
        .frame(height: isCompact ? Theme.savedRowHeight : row.isDev ? Theme.rowHeight : Theme.otherRowHeight)
        .background {
            if isHovered { RoundedRectangle(cornerRadius: Theme.rowRadius).fill(.quaternary) }
        }
        .contentShape(.rect)
        .onContinuousHover { phase in
            if case .active = phase { onHover(true) } else { onHover(false) }
        }
        .onTapGesture(perform: click)
        .contextMenu { menu }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityActions { menu }
    }

    @ViewBuilder private var status: some View {
        if isBusy {
            ProgressView().controlSize(.mini)
        } else if row.server != nil || activity?.isProblem == true {
            Circle().fill(activity?.isProblem == true ? .orange : Theme.green).frame(width: Theme.dot, height: Theme.dot)
        } else {
            Image(systemName: "play.fill").imageScale(.small).foregroundStyle(.secondary)
        }
    }

    private var detail: some View {
        TimelineView(.everyMinute) { context in
            if let activity {
                Text(activity.words)
                    .foregroundStyle(activity.isProblem ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .fixedSize()
            } else if let server = row.server {
                let age = server.isMacOS ? "macOS" : server.age(at: context.date)
                Text(server.isDev ? "\(server.main.name.lowercased()) · \(age)" : age).foregroundStyle(.secondary)
            } else {
                Text(row.saved?.command ?? "")
                    .font(Theme.mono(.callout))
                    .foregroundStyle(.secondary)
            }
        }
        .font(isCompact ? .callout : .subheadline)
        .lineLimit(1)
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case .didntStart, .finished:
            if isCompact { detail }
            LabelledButton(title: "Show Log") { showLog() }
        case .folderNotFound:
            if isCompact { detail }
            LabelledButton(title: "Edit…") { row.saved.map { edit($0.id) } }
        case .didntStop:
            if isCompact { detail }
            LabelledButton(title: "Force Stop", tint: .red) { ports.stop(row, force: true) }
        case .starting where isHovered:
            stopButton
                .padding(.trailing, Theme.rowTrailingButtons)
        case .starting, .stopping:
            if isCompact { detail.padding(.trailing, Theme.rowTrailing) }
        case nil:
            if let server = row.server {
                if isHovered { buttons(server) } else if let port = server.port { label(port, of: server) }
            } else if isCompact {
                detail.padding(.trailing, Theme.rowTrailing)
            }
        }
    }

    private func label(_ port: UInt16, of server: Server) -> some View {
        let more = server.ports.count > 1 ? " +\(server.ports.count - 1)" : ""
        return Text("\(Text(":").foregroundStyle(.secondary))\(String(port))\(Text(more).foregroundStyle(.secondary))")
            .font(Theme.mono().weight(.medium))
            .foregroundStyle(server.isDev ? .primary : .secondary)
            .fixedSize()
            .padding(.trailing, Theme.rowTrailing)
    }

    private func buttons(_ server: Server) -> some View {
        HStack(spacing: Theme.buttonGap) {
            if server.isDev, row.saved == nil {
                IconButton(symbol: "plus", label: "Save Server") { add(server) }
            }
            if let url = server.url {
                IconButton(symbol: copied ? "checkmark" : "doc.on.doc", label: "Copy URL") { copy(url) }
            }
            if server.isDev { stopButton }
        }
        .padding(.trailing, Theme.rowTrailingButtons)
    }

    private var stopButton: some View {
        IconButton(symbol: "stop.circle", label: "Stop", hoverTint: .red) { ports.stop(row) }
    }

    @ViewBuilder private var menu: some View {
        if let url = row.server?.url {
            Button("Open in Browser") { open(url) }
            Button("Copy URL") { ports.copy(url) }
        } else if row.server == nil, !isBusy {
            Button("Start", action: click)
        }
        if row.isDev {
            Button("Show in Finder") {
                dismiss()
                ports.showInFinder(row)
            }
            if ports.hasLog(row) {
                Button("Show Log", action: showLog)
            }
            Divider()
            if activity == .didntStop {
                Button("Force Stop") { ports.stop(row, force: true) }
            } else if row.server != nil || isBusy {
                Group {
                    if row.saved != nil {
                        Button("Restart") { ports.stop(row, thenStart: true) }
                    }
                    Button("Stop") { ports.stop(row) }
                }
                .disabled(activity?.isStopping == true)
            }
            Divider()
            if let saved = row.saved {
                Button("Edit…") { edit(saved.id) }
                Button("Remove…") { remove(saved) }
            } else if let server = row.server {
                Button("Save Server") { add(server) }
            }
        }
    }

    /// Ignored while it's busy, so a double-click never starts two, or opens one that's stopping. One
    /// running without a port has no page to open, so it shows its log.
    private func click() {
        if isBusy { return }
        if let url = row.server?.url {
            open(url)
        } else if row.server != nil {
            showLog()
        } else if let saved = row.saved {
            if saved.command.isEmpty { edit(saved.id) } else { ports.start(saved) }
        }
    }

    private func open(_ url: URL) {
        dismiss()
        ports.open(url)
    }

    private func showLog() {
        guard let saved = row.saved else { return }
        dismiss()
        ports.showLog(saved)
    }

    private func remove(_ saved: SavedServer) {
        dismiss()
        if confirmRemoval(of: saved) { ports.remove(saved.id) }
    }

    private func add(_ server: Server) {
        if let guess = ports.add(server) { edit(guess) }
    }

    private func copy(_ url: URL) {
        ports.copy(url)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
        }
    }
}

/// Under the pointer it fills, with `hoverTint` if it has one (Stop's red).
struct IconButton: View {
    let symbol: String
    let label: String
    var hoverTint: Color?
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        let fill = hovering ? hoverTint : nil
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                .foregroundStyle(fill.map { AnyShapeStyle($0) } ?? AnyShapeStyle(hovering ? .primary : .secondary))
                .background {
                    let shape = RoundedRectangle(cornerRadius: Theme.buttonRadius)
                    if let fill { shape.fill(fill.opacity(Theme.tint)) } else if hovering { shape.fill(.quaternary) }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct LabelledButton: View {
    let title: String
    var tint: Color = .primary
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.callout.weight(.semibold))
            .foregroundStyle(tint)
            .fixedSize()
            .padding(.horizontal, Theme.labelPadding)
            .frame(height: Theme.buttonSize)
            .background(tint.opacity(Theme.tint), in: .rect(cornerRadius: Theme.buttonRadius))
            .padding(.trailing, Theme.rowTrailingLabel)
    }
}
