import AppKit

final class PasteFriendlyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        guard let chars = event.charactersIgnoringModifiers?.lowercased(), chars.count == 1 else {
            return super.performKeyEquivalent(with: event)
        }

        switch chars {
        case "v":
            return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
        case "c":
            return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
        case "x":
            return NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self)
        case "a":
            return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)
        default:
            return super.performKeyEquivalent(with: event)
        }
    }
}

final class SettingsWindowController: NSWindowController {
    private let tokenField = NSTextField()
    private let instanceField = NSTextField()
    private let intervalField = NSTextField()
    private let messageLabel = NSTextField(labelWithString: "")
    private let onSave: (AppConfig) -> Void
    private var current: AppConfig

    init(config: AppConfig, onSave: @escaping (AppConfig) -> Void) {
        self.current = config
        self.onSave = onSave

        let contentSize = NSSize(width: 520, height: 260)
        let window = PasteFriendlyWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "VPS Usage 配置"
        window.center()
        super.init(window: window)
        buildUI()
        fill(config)
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        let tokenLabel = label("Vultr API Token")
        let instanceLabel = label("Instance ID")
        let intervalLabel = label("刷新间隔（分钟）")

        let saveButton = NSButton(title: "保存", target: self, action: #selector(saveTapped))
        let cancelButton = NSButton(title: "关闭", target: self, action: #selector(closeTapped))

        tokenField.placeholderString = "粘贴 Vultr API Token"
        tokenField.isEditable = true
        tokenField.isSelectable = true
        instanceField.isEditable = true
        instanceField.isSelectable = true

        messageLabel.textColor = .systemRed
        messageLabel.alignment = .left

        let stack = NSStackView(views: [
            row(tokenLabel, tokenField),
            row(instanceLabel, instanceField),
            row(intervalLabel, intervalField),
            messageLabel,
            buttonsRow(saveButton, cancelButton)
        ])
        stack.orientation = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20)
        ])

        tokenField.nextKeyView = instanceField
        instanceField.nextKeyView = intervalField
        intervalField.nextKeyView = saveButton
        window?.initialFirstResponder = tokenField
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 13, weight: .medium)
        return field
    }

    private func row(_ left: NSView, _ right: NSView) -> NSStackView {
        left.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let row = NSStackView(views: [left, right])
        row.orientation = .horizontal
        row.spacing = 12
        return row
    }

    private func buttonsRow(_ save: NSButton, _ cancel: NSButton) -> NSStackView {
        let spacer = NSView()
        let row = NSStackView(views: [spacer, cancel, save])
        row.orientation = .horizontal
        row.spacing = 10
        return row
    }

    private func fill(_ config: AppConfig) {
        tokenField.stringValue = config.apiToken
        instanceField.stringValue = config.instanceID
        intervalField.stringValue = String(config.refreshIntervalMinutes)
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(sender)
        window?.makeFirstResponder(tokenField)
    }

    @objc private func saveTapped() {
        let token = tokenField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let instanceID = instanceField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let interval = Int(intervalField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 10

        guard !token.isEmpty else {
            messageLabel.stringValue = "API Token 不能为空。"
            return
        }
        guard !instanceID.isEmpty else {
            messageLabel.stringValue = "Instance ID 不能为空。"
            return
        }
        guard interval > 0 else {
            messageLabel.stringValue = "刷新间隔必须大于 0。"
            return
        }

        messageLabel.stringValue = ""
        current = AppConfig(apiToken: token, instanceID: instanceID, refreshIntervalMinutes: interval)
        onSave(current)
        close()
    }

    @objc private func closeTapped() {
        close()
    }

}
