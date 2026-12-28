import ServiceManagement
import SwiftUI

/// The panel's ••• menu. A system menu built each time it opens: a SwiftUI `Menu` kept showing the
/// login checkmark from before a change, and left out ⌘Q until it redrew.
struct MoreMenu: NSViewRepresentable {
    let updater: Updater
    let showServers: () -> Void

    func makeNSView(context: Context) -> NSButton {
        let image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "More")!
        let button = NSButton(image: image, target: context.coordinator, action: #selector(Coordinator.show(_:)))
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.dismiss = context.environment.dismiss
        context.coordinator.updater = updater
        context.coordinator.showServers = showServers
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        var dismiss: DismissAction?
        var updater: Updater?
        var showServers: (() -> Void)?

        @objc func show(_ button: NSButton) {
            let menu = NSMenu()
            menu.addItem(withTitle: "Saved Servers…", action: #selector(servers), keyEquivalent: "").target = self
            menu.addItem(.separator())
            let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
            login.target = self
            login.state = LoginItem.isOn ? .on : .off
            menu.addItem(withTitle: "Show Logs In", action: nil, keyEquivalent: "").submenu = logApps()
            #if !DEBUG
            let update = updater?.newVersion.map { "Update to \($0)…" } ?? "Check for Updates…"
            menu.addItem(withTitle: update, action: #selector(checkForUpdates), keyEquivalent: "").target = self
            #endif
            menu.addItem(withTitle: "About Urchin", action: #selector(about), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Urchin", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            let below = NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + Theme.menuGap : -Theme.menuGap)
            menu.popUp(positioning: nil, at: below, in: button)
        }

        private func logApps() -> NSMenu {
            let menu = NSMenu()
            let chosen = LogApp.terminal
            for app in [nil] + LogApp.terminals {
                let name = app?.deletingPathExtension().lastPathComponent ?? "Console"
                let item = menu.addItem(withTitle: name, action: #selector(chooseLogApp(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = app
                item.state = app == chosen ? .on : .off
            }
            return menu
        }

        @objc private func chooseLogApp(_ item: NSMenuItem) {
            LogApp.terminal = item.representedObject as? URL
        }

        @objc private func servers() {
            showServers?()
        }

        @objc private func toggleLogin() {
            LoginItem.isOn.toggle()
        }

        @objc private func checkForUpdates() {
            dismiss?()
            updater?.check()
        }

        @objc private func about() {
            // The panel floats above other windows and would cover About.
            dismiss?()
            let centered = NSMutableParagraphStyle()
            centered.alignment = .center
            let credits = NSAttributedString(string: "Start, stop and open dev servers", attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: centered,
            ])
            // A menu bar app isn't frontmost, so About would open behind the user's windows.
            NSApp.activate()
            NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        }
    }
}

/// Open at Login belongs to the system: read from SMAppService each time, never stored.
enum LoginItem {
    static var isOn: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            try? newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            // Turned off in System Settings, it can only be turned back on there.
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        }
    }
}
