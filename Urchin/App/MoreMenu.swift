import ServiceManagement
import SwiftUI

/// The panel's ••• menu. A system menu built each time it opens: a SwiftUI `Menu` kept showing the
/// login checkmark from before a change, and left out ⌘Q until it redrew.
struct MoreMenu: NSViewRepresentable {
    func makeNSView(context: Context) -> NSButton {
        let image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "More")!
        let button = NSButton(image: image, target: context.coordinator, action: #selector(Coordinator.show(_:)))
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.dismiss = context.environment.dismiss
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        var dismiss: DismissAction?

        @objc func show(_ button: NSButton) {
            let menu = NSMenu()
            let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
            login.target = self
            login.state = LoginItem.isOn ? .on : .off
            menu.addItem(withTitle: "About Urchin", action: #selector(about), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Urchin", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            let below = NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + 4 : -4)
            menu.popUp(positioning: nil, at: below, in: button)
        }

        @objc private func toggleLogin() {
            LoginItem.isOn.toggle()
        }

        @objc private func about() {
            // The panel floats above other windows and would cover About.
            dismiss?()
            let centered = NSMutableParagraphStyle()
            centered.alignment = .center
            let credits = NSAttributedString(string: "The dev servers running on your Mac", attributes: [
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
