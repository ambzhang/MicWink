import AppKit

private let dialogInk = NSColor(srgbRed: 0.13, green: 0.15, blue: 0.28, alpha: 1)
private let dialogAccent = NSColor(srgbRed: 0.27, green: 0.34, blue: 0.61, alpha: 1)

private final class DialogPanel: NSPanel {
    override func cancelOperation(_ sender: Any?) {
        if let parent = sheetParent { parent.endSheet(self, returnCode: .cancel) }
        else { NSApp.stopModal(withCode: .cancel) }
    }
}

private final class DialogSurface: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let colors = [
            NSColor(srgbRed: 0.88, green: 0.93, blue: 1, alpha: solid ? 1 : 0.88),
            NSColor(srgbRed: 0.86, green: 0.83, blue: 0.97, alpha: solid ? 1 : 0.88)
        ]
        NSGradient(colors: colors)?.draw(in: bounds, angle: -25)
    }
}

private final class DialogButton: NSButton {
    var fill = NSColor.white.withAlphaComponent(0.72)
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.6, dy: 0.6), xRadius: 8, yRadius: 8)
        (isHighlighted ? fill.blended(withFraction: 0.10, of: dialogAccent) ?? fill : fill).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.72).setStroke()
        path.stroke()
        let title = attributedTitle
        title.draw(at: NSPoint(x: (bounds.width-title.size().width)/2, y: (bounds.height-title.size().height)/2))
    }
}

/// All app-owned confirmations and keyboard capture use the same sheet and retain AppKit key handling.
@MainActor final class GlassDialog: NSObject {
    enum Purpose { case shortcut, recording, trash, notice }
    let window: NSPanel
    let messageText: String
    let buttons: [NSButton]
    let feedback: NSTextField?

    init(_ purpose: Purpose, title: String, detail: String, actions: [String], parent: NSWindow?) {
        let width = min(408, max(316, (parent?.frame.width ?? 440) - 28))
        self.messageText = title
        let panel = DialogPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 200),
                            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window = panel
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .aqua)
        panel.title = title
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(kind)?.isHidden = true }
        let glass = NSVisualEffectView()
        glass.material = .popover
        glass.state = .active
        let surface = DialogSurface()
        panel.contentView = glass
        surface.frame = glass.bounds
        surface.autoresizingMask = [.width, .height]
        glass.addSubview(surface)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: surface.topAnchor, constant: 22)
        ])
        func label(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = .systemFont(ofSize: size, weight: weight)
            field.textColor = color
            field.preferredMaxLayoutWidth = width - 44
            field.setContentCompressionResistancePriority(.required, for: .vertical)
            return field
        }
        let heading = label(title, size: 19, weight: .semibold, color: dialogInk)
        let body = label(detail, size: 13, weight: .regular, color: dialogInk.withAlphaComponent(0.84))
        for field in [heading, body] {
            stack.addArrangedSubview(field)
            field.widthAnchor.constraint(equalToConstant: width - 44).isActive = true
        }
        if purpose == .shortcut {
            let hint = label(L("等待按键…", "Waiting for shortcut…"), size: 14, weight: .semibold, color: dialogAccent)
            hint.alignment = .center
            hint.preferredMaxLayoutWidth = width - 64
            let box = NSView()
            box.wantsLayer = true
            box.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.57).cgColor
            box.layer?.cornerRadius = 10
            box.layer?.borderWidth = 1
            box.layer?.borderColor = NSColor.white.withAlphaComponent(0.78).cgColor
            box.addSubview(hint)
            hint.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(box)
            NSLayoutConstraint.activate([box.widthAnchor.constraint(equalToConstant: width-44), box.heightAnchor.constraint(equalToConstant: 54),
                hint.centerYAnchor.constraint(equalTo: box.centerYAnchor),
                hint.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
                hint.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10)])
            feedback = hint
        } else { feedback = nil }

        let row = NSStackView()
        row.spacing = 8
        row.orientation = .horizontal
        row.distribution = .fill
        row.addArrangedSubview(NSView())
        var made = [NSButton]()
        for (index, action) in actions.enumerated() {
            let button = DialogButton()
            button.isBordered = false
            button.setButtonType(.momentaryPushIn)
            button.tag = index
            button.title = action
            button.setAccessibilityLabel(action)
            let primary = (purpose == .recording && index == 1) || purpose == .notice
            let destructive = purpose == .trash && index == 1
            let color = primary ? NSColor.white : destructive ? NSColor(srgbRed: 0.50, green: 0.16, blue: 0.23, alpha: 1) : dialogInk
            button.attributedTitle = NSAttributedString(string: action, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: color])
            if primary { button.fill = dialogAccent }
            if destructive { button.fill = NSColor(srgbRed: 1, green: 0.91, blue: 0.93, alpha: 0.94) }
            row.addArrangedSubview(button)
            NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: max(76, ceil(button.attributedTitle.size().width)+24)),
                                          button.heightAnchor.constraint(equalToConstant: 34)])
            made.append(button)
        }
        buttons = made
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalToConstant: width-44).isActive = true
        stack.setCustomSpacing(18, after: stack.arrangedSubviews[stack.arrangedSubviews.count-2])
        super.init()
        for button in buttons { button.target = self; button.action = #selector(clicked(_:)) }
        if let first = buttons.first { first.keyEquivalent = "\r"; panel.initialFirstResponder = first }
        surface.layoutSubtreeIfNeeded()
        panel.setContentSize(NSSize(width: width, height: ceil(stack.fittingSize.height) + 44))
    }

    @objc private func clicked(_ sender: NSButton) {
        let response: NSApplication.ModalResponse = sender.tag == 0 ? .alertFirstButtonReturn : .alertSecondButtonReturn
        if let parent = window.sheetParent { parent.endSheet(window, returnCode: response) }
        else { NSApp.stopModal(withCode: response) }
    }

    func begin(on parent: NSWindow, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        parent.beginSheet(window, completionHandler: completion)
    }

    func showModal() {
        window.center()
        NSApp.runModal(for: window)
        window.orderOut(nil)
    }
}
