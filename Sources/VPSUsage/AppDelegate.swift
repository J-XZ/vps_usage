import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ConfigStore()
    private let client = VultrClient()

    private var statusItem: NSStatusItem!
    private var refreshItem: NSMenuItem!
    private var instanceItem: NSMenuItem!
    private var cycleItem: NSMenuItem!
    private var usageItem: NSMenuItem!
    private var updatedItem: NSMenuItem!
    private var messageItem: NSMenuItem!

    private var refreshTimer: Timer?
    private var settingsWindow: SettingsWindowController?
    private var currentConfig: AppConfig!
    private var lastSnapshot: UsageSnapshot?
    private var refreshTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        currentConfig = store.load()
        setupMenuBar()
        applyRefreshTimer()

        if currentConfig.isComplete {
            refreshNow()
        } else {
            updateStatus("VPS: --")
            messageItem.title = "请先完成配置"
            openSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
        refreshTask?.cancel()
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.title = "VPS: --"
            if let image = trafficStatusImage() {
                image.isTemplate = true
                button.image = image
                button.imagePosition = .imageLeading
                button.imageScaling = .scaleProportionallyDown
            }
        }

        let menu = NSMenu()
        instanceItem = NSMenuItem(title: "实例: --", action: nil, keyEquivalent: "")
        cycleItem = NSMenuItem(title: "周期: --", action: nil, keyEquivalent: "")
        usageItem = NSMenuItem(title: "用量: --", action: nil, keyEquivalent: "")
        updatedItem = NSMenuItem(title: "最近刷新: --", action: nil, keyEquivalent: "")
        messageItem = NSMenuItem(title: "状态: 待初始化", action: nil, keyEquivalent: "")
        refreshItem = NSMenuItem(title: "手动刷新", action: #selector(handleRefresh), keyEquivalent: "r")
        refreshItem.target = self

        let settingsItem = NSMenuItem(title: "配置", action: #selector(handleSettings), keyEquivalent: ",")
        settingsItem.target = self
        let quitItem = NSMenuItem(title: "退出", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self

        menu.items = [
            instanceItem,
            cycleItem,
            usageItem,
            updatedItem,
            messageItem,
            .separator(),
            refreshItem,
            settingsItem,
            .separator(),
            quitItem
        ]
        statusItem.menu = menu
    }

    private func applyRefreshTimer() {
        refreshTimer?.invalidate()
        let interval = TimeInterval(max(currentConfig.refreshIntervalMinutes, 1) * 60)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshNow()
            }
        }
    }

    @objc private func handleRefresh() {
        refreshNow()
    }

    @objc private func handleSettings() {
        openSettings()
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }

    private func openSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(config: currentConfig) { [weak self] newConfig in
                guard let self else { return }
                do {
                    try self.store.save(newConfig)
                    self.currentConfig = newConfig
                    self.applyRefreshTimer()
                    self.messageItem.title = "配置已保存"
                    self.refreshNow()
                } catch {
                    self.messageItem.title = "保存失败: \(error.localizedDescription)"
                }
            }
        }
        settingsWindow?.showWindow(nil)
        settingsWindow?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refreshNow() {
        guard currentConfig.isComplete else {
            messageItem.title = "配置不完整，请先填写配置"
            updateStatus("VPS: --")
            return
        }
        guard refreshTask == nil else { return }

        refreshItem.isEnabled = false
        messageItem.title = "状态: 刷新中..."
        updateStatus("刷新中...")

        refreshTask = Task { [weak self] in
            guard let self else { return }
            defer {
                Task { @MainActor in
                    self.refreshTask = nil
                    self.refreshItem.isEnabled = true
                }
            }

            do {
                let snapshot = try await self.client.fetchUsage(config: self.currentConfig)
                await MainActor.run {
                    self.lastSnapshot = snapshot
                    self.render(snapshot)
                }
            } catch {
                await MainActor.run {
                    self.renderError(error)
                }
            }
        }
    }

    private func render(_ snapshot: UsageSnapshot) {
        updateStatus(UsageCalculator.menuBarText(from: snapshot))
        instanceItem.title = "实例: \(currentConfig.instanceID)"
        cycleItem.title = "周期: \(dateText(snapshot.cycleStart)) ~ \(dateText(snapshot.cycleEnd))"
        usageItem.title = "用量: \(UsageCalculator.detailSummary(from: snapshot))"
        updatedItem.title = "最近刷新: \(dateTimeText(snapshot.refreshedAt))"
        messageItem.title = "状态: 正常"
    }

    private func renderError(_ error: Error) {
        if let snapshot = lastSnapshot {
            updateStatus(UsageCalculator.menuBarText(from: snapshot))
            updatedItem.title = "最近刷新: \(dateTimeText(snapshot.refreshedAt))（缓存）"
        } else {
            updateStatus("VPS: --")
            updatedItem.title = "最近刷新: --"
        }
        messageItem.title = "状态: \(error.localizedDescription)"
    }

    private func updateStatus(_ text: String) {
        statusItem.button?.title = text
    }

    private func trafficStatusImage() -> NSImage? {
        let symbolName = "arrow.up.arrow.down"
        guard let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Bandwidth") else {
            return nil
        }

        let pointSize: CGFloat = 18
        let config = NSImage.SymbolConfiguration(pointSize: pointSize * 0.92, weight: .regular)
        let configured = image.withSymbolConfiguration(config) ?? image
        configured.size = NSSize(width: pointSize, height: pointSize)
        return configured
    }

    private func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: date)
    }

    private func dateTimeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .medium
        return f.string(from: date)
    }
}
