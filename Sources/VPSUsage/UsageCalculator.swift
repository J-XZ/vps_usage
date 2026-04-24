import Foundation

enum UsageCalculator {
    static func menuBarText(from snapshot: UsageSnapshot) -> String {
        let remainingRounded = max(0, Int(round(snapshot.remainingGB)))
        let remainingPercent = snapshot.totalGB > 0
            ? ((snapshot.remainingGB / snapshot.totalGB) * 100)
            : 0
        let percentText = String(format: "%.1f", max(0, min(remainingPercent, 100)))
        return "\(snapshot.daysLeft)天|\(remainingRounded)GB(\(percentText)%)"
    }

    static func detailSummary(from snapshot: UsageSnapshot) -> String {
        let used = format(snapshot.usedGB)
        let total = format(snapshot.totalGB)
        let remaining = format(snapshot.remainingGB)
        let percent = String(format: "%.1f", snapshot.usagePercent)
        return "已用 \(used) GB / 总量 \(total) GB (剩余 \(remaining) GB, \(percent)%)"
    }

    static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
