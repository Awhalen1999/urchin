import SwiftUI

/// One server. A click opens it; on hover, Copy URL (and Stop, for a dev server) take the port's
/// place, so nothing on the row moves.
struct ServerRow: View {
    let server: Server
    let ports: Ports
    let isHovered: Bool
    let onHover: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var stop: Ports.Stop? { ports.stops[server.port] }
    private var isStopping: Bool {
        if case .stopping = stop { return true }
        return false
    }
    /// Other ports, and a server that's stopping, are quieter.
    private var isLive: Bool { server.isDev && !isStopping }

    var body: some View {
        HStack(spacing: Theme.rowSpacing) {
            if server.isDev {
                status
                    .frame(width: Theme.statusWidth)
            }
            VStack(alignment: .leading, spacing: Theme.textSpacing) {
                Text(server.name)
                    .fontWeight(server.isDev ? .semibold : .regular)
                    .foregroundStyle(isLive ? .primary : .secondary)
                    .lineLimit(1)
                TimelineView(.everyMinute) { context in
                    detail(at: context.date)
                }
                .font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
                .fixedSize()
        }
        // An other port has no status, so its name lines up with the "Other ports" label.
        .padding(.leading, server.isDev ? Theme.rowLeading : Theme.headerInset)
        .frame(height: server.isDev ? Theme.rowHeight : Theme.otherRowHeight)
        .background {
            if isHovered { RoundedRectangle(cornerRadius: Theme.rowRadius).fill(.quaternary) }
        }
        .contentShape(.rect)
        .onContinuousHover { phase in
            if case .active = phase { onHover(true) } else { onHover(false) }
        }
        // A stopping server is going away: a double-clicked Stop mustn't open it.
        .onTapGesture { if !isStopping { open() } }
        .contextMenu { menu }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Copy URL") { ports.copy(server) }
    }

    /// A dev server's: other ports never stop, so they have none.
    @ViewBuilder private var status: some View {
        switch stop {
        case .stopping: ProgressView().controlSize(.mini)
        case .didntStop: Circle().fill(.orange).frame(width: Theme.dot, height: Theme.dot)
        case nil: Circle().fill(.green).frame(width: Theme.dot, height: Theme.dot)
        }
    }

    @ViewBuilder private func detail(at now: Date) -> some View {
        switch stop {
        case .stopping: Text("Stopping…").foregroundStyle(.secondary)
        case .didntStop: Text("Didn’t stop").foregroundStyle(.orange)
        case nil where server.isDev: Text("\(server.process) · \(server.age(at: now))").foregroundStyle(.secondary)
        case nil: Text(server.isMacOS ? "macOS" : server.age(at: now)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var trailing: some View {
        if stop == .didntStop {
            Button("Force Stop") { ports.stop(server, force: true) }
                .buttonStyle(.plain)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.red)
                .padding(.horizontal, Theme.forceStopPadding)
                .frame(height: Theme.buttonSize)
                .background(.red.opacity(Theme.tint), in: .rect(cornerRadius: Theme.buttonRadius))
                .padding(.trailing, Theme.rowTrailingForceStop)
        } else if isHovered && stop == nil {
            HStack(spacing: Theme.buttonGap) {
                RowButton(symbol: copied ? "checkmark" : "doc.on.doc", label: "Copy URL",
                          lit: copied ? .green : nil, action: copy)
                if server.isDev {
                    RowButton(symbol: "stop.circle", label: "Stop", hoverTint: .red) { ports.stop(server) }
                }
            }
            .padding(.trailing, Theme.rowTrailingButtons)
        } else {
            let more = server.ports.count > 1 ? " +\(server.ports.count - 1)" : ""
            Text("\(Text(":").foregroundStyle(.secondary))\(String(server.port))\(Text(more).foregroundStyle(.secondary))")
                .font(.body.monospaced().weight(.medium))
                .foregroundStyle(isLive ? .primary : .secondary)
                .padding(.trailing, Theme.rowTrailing)
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Open in Browser", action: open)
        Button("Copy URL") { ports.copy(server) }
        if server.isDev {
            Button("Show in Finder") {
                dismiss()
                ports.showInFinder(server)
            }
            Divider()
            if stop == .didntStop {
                Button("Force Stop") { ports.stop(server, force: true) }
            } else {
                Button("Stop") { ports.stop(server) }
                    .disabled(stop != nil)
            }
        }
    }

    private func open() {
        dismiss()
        ports.open(server)
    }

    private func copy() {
        ports.copy(server)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
        }
    }
}

/// Copy URL or Stop on a hovered row. Under the pointer it fills, with `hoverTint` if it has one
/// (Stop's red); `lit` fills it whatever the pointer does (Copy URL's green check).
private struct RowButton: View {
    let symbol: String
    let label: String
    var hoverTint: Color?
    var lit: Color?
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        let fill = lit ?? (hovering ? hoverTint : nil)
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
