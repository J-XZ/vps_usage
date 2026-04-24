import Foundation

struct AppConfig {
    var apiToken: String
    var instanceID: String
    var refreshIntervalMinutes: Int

    var isComplete: Bool {
        !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !instanceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct UsageSnapshot {
    let cycleStart: Date
    let cycleEnd: Date
    let totalGB: Double
    let usedGB: Double
    let refreshedAt: Date

    var remainingGB: Double {
        max(totalGB - usedGB, 0)
    }

    /// 已用流量占总配额比例（0~100）
    var usedPercent: Double {
        guard totalGB > 0 else { return 0 }
        return min(max((usedGB / totalGB) * 100, 0), 100)
    }

    /// 剩余可用流量占总配额比例（0~100）
    var remainingPercent: Double {
        guard totalGB > 0 else { return 0 }
        return min(max((remainingGB / totalGB) * 100, 0), 100)
    }

    var daysLeft: Int {
        let now = Date()
        let secondsLeft = cycleEnd.timeIntervalSince(now)
        return max(0, Int(ceil(secondsLeft / 86_400)))
    }
}

enum AppError: LocalizedError {
    case missingConfig
    case invalidResponse
    case apiError(statusCode: Int, message: String)
    case decodeError(String)
    case installError(String)

    var errorDescription: String? {
        switch self {
        case .missingConfig:
            return "配置不完整，请先填写 Vultr API Token 和 Instance ID。"
        case .invalidResponse:
            return "接口返回格式异常。"
        case let .apiError(statusCode, message):
            return "Vultr API 错误 (\(statusCode)): \(message)"
        case let .decodeError(msg):
            return "数据解析失败: \(msg)"
        case let .installError(msg):
            return "安装失败: \(msg)"
        }
    }
}
