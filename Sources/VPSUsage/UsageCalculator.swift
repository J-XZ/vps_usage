import Foundation

enum UsageCalculator {
    static func menuBarText(from snapshot: UsageSnapshot) -> String {
        let remainingRounded = max(0, Int(round(snapshot.remainingGB)))
        let percentText = String(format: "%.1f", snapshot.remainingPercent)
        return "\(snapshot.daysLeft)天|\(remainingRounded)GB(\(percentText)%)"
    }

    static func detailSummary(from snapshot: UsageSnapshot) -> String {
        let used = format(snapshot.usedGB)
        let total = format(snapshot.totalGB)
        let remaining = format(snapshot.remainingGB)
        let percent = String(format: "%.1f", snapshot.remainingPercent)
        return "已用 \(used) GB / 总量 \(total) GB (剩余 \(remaining) GB, 剩余 \(percent)%)"
    }

    static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
