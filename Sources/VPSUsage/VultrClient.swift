import Foundation

final class VultrClient {
    private let baseURL = URL(string: "https://api.vultr.com/v2")!
    private let session: URLSession

    private struct InstanceDetails {
        let allowedBandwidthGB: Double
        let createdAt: Date?
    }

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchUsage(config: AppConfig) async throws -> UsageSnapshot {
        guard config.isComplete else { throw AppError.missingConfig }

        async let bandwidthCycle = fetchBandwidthCycle(token: config.apiToken)
        async let instance = fetchInstanceDetails(token: config.apiToken, instanceID: config.instanceID)
        async let used = fetchUsedBandwidthGB(token: config.apiToken, instanceID: config.instanceID)

        let resolvedInstance = try await instance
        let resolvedBandwidthCycle = try await bandwidthCycle
        let now = Date()
        let cycle = resolvedInstance.createdAt
            .flatMap { deriveSubscriptionCycle(from: $0, now: now) } ?? resolvedBandwidthCycle

        let result = try await UsageSnapshot(
            cycleStart: cycle.start,
            cycleEnd: cycle.end,
            totalGB: resolvedInstance.allowedBandwidthGB,
            usedGB: used,
            refreshedAt: Date()
        )
        return result
    }

    private func fetchBandwidthCycle(token: String) async throws -> (start: Date, end: Date) {
        let json = try await requestJSON(path: "/account/bandwidth", token: token)
        guard let root = json as? [String: Any] else { throw AppError.invalidResponse }

        // 1) 优先 current_month_projected：这是“整月投影结束时间”，不会落在“当前时刻”。
        if
            let bandwidth = root["bandwidth"] as? [String: Any],
            let projected = bandwidth["current_month_projected"] as? [String: Any],
            let cycle = tryParseCycle(from: projected)
        {
            return cycle
        }

        // 2) 其次尝试同层的其他完整周期字段。
        if
            let bandwidth = root["bandwidth"] as? [String: Any],
            let cycle = tryParseCycle(from: bandwidth)
        {
            return normalizedCycle(cycle)
        }

        if let cycle = tryParseCycle(from: root) {
            return normalizedCycle(cycle)
        }

        // 3) 最后才兜底 current_month_to_date，并做周期归一化。
        if
            let bandwidth = root["bandwidth"] as? [String: Any],
            let current = bandwidth["current_month_to_date"] as? [String: Any]
        {
            return normalizedCycle(try parseCycle(from: current))
        }

        if
            let current = root["current_month_to_date"] as? [String: Any]
        {
            return normalizedCycle(try parseCycle(from: current))
        }

        throw AppError.decodeError("未找到 current_month_to_date")
    }

    private func deriveSubscriptionCycle(from createdAt: Date, now: Date) -> (start: Date, end: Date)? {
        let calendar = Calendar(identifier: .gregorian)
        var start = createdAt
        var end = createdAt

        var guardLoop = 0
        while end <= now && guardLoop < 240 {
            start = end
            guard let next = calendar.date(byAdding: .month, value: 1, to: end) else { return nil }
            end = next
            guardLoop += 1
        }

        if end <= now { return nil }
        return (start, end)
    }

    private func tryParseCycle(from dict: [String: Any]) -> (start: Date, end: Date)? {
        do {
            return try parseCycle(from: dict)
        } catch {
            return nil
        }
    }

    private func parseCycle(from dict: [String: Any]) throws -> (start: Date, end: Date) {
        let start = try parseDate(
            value: dict["timestamp_start"] ??
                dict["cycle_start"] ??
                dict["date_start"] ??
                dict["start"]
        )
        let end = try parseDate(
            value: dict["timestamp_end"] ??
                dict["cycle_end"] ??
                dict["date_end"] ??
                dict["end"]
        )

        guard end >= start else {
            throw AppError.decodeError("周期结束时间早于开始时间")
        }
        return (start, end)
    }

    private func normalizedCycle(_ cycle: (start: Date, end: Date)) -> (start: Date, end: Date) {
        let now = Date()
        let seconds = cycle.end.timeIntervalSince(cycle.start)
        let nearNow = abs(cycle.end.timeIntervalSince(now)) < 3_600

        // 当接口返回的是“月初到当前时刻”（MTD）区间时，end 可能接近 now。
        // 这种情况下按 start 所在月推导到“下月月初”作为计费周期结束。
        if nearNow || seconds < 7 * 86_400 {
            return (cycle.start, startOfNextMonth(from: cycle.start))
        }
        return cycle
    }

    private func startOfNextMonth(from date: Date) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month], from: date)
        let firstDayOfMonth = calendar.date(from: components) ?? date
        return calendar.date(byAdding: DateComponents(month: 1), to: firstDayOfMonth) ?? date
    }

    private func parseDate(value: Any?) throws -> Date {
        if let number = value as? TimeInterval {
            return Date(timeIntervalSince1970: normalizeUnixTimestamp(number))
        }
        if let string = value as? String {
            if let number = TimeInterval(string) {
                return Date(timeIntervalSince1970: normalizeUnixTimestamp(number))
            }
            let iso = ISO8601DateFormatter()
            if let date = iso.date(from: string) {
                return date
            }
        }
        throw AppError.decodeError("timestamp 解析失败")
    }

    private func normalizeUnixTimestamp(_ raw: TimeInterval) -> TimeInterval {
        // 部分接口返回毫秒级 Unix 时间戳，这里统一归一化为秒。
        if raw > 9_999_999_999 {
            return raw / 1000
        }
        return raw
    }

    private func fetchInstanceDetails(token: String, instanceID: String) async throws -> InstanceDetails {
        let path = "/instances/\(instanceID)"
        let json = try await requestJSON(path: path, token: token)
        guard let root = json as? [String: Any] else { throw AppError.invalidResponse }

        var allowedBandwidth: Double?
        var createdAt: Date?

        if
            let instance = root["instance"] as? [String: Any],
            let value = asDouble(instance["allowed_bandwidth"])
        {
            allowedBandwidth = value
            createdAt = parseISODate(instance["date_created"])
        }
        if allowedBandwidth == nil, let value = asDouble(root["allowed_bandwidth"]) {
            allowedBandwidth = value
            createdAt = parseISODate(root["date_created"])
        }
        guard let total = allowedBandwidth else {
            throw AppError.decodeError("未找到 allowed_bandwidth")
        }
        return InstanceDetails(allowedBandwidthGB: total, createdAt: createdAt)
    }

    private func fetchUsedBandwidthGB(token: String, instanceID: String) async throws -> Double {
        let path = "/instances/\(instanceID)/bandwidth"
        let json = try await requestJSON(path: path, token: token)
        let bytes = try sumBandwidthBytesFromRoot(json)
        return bytes / 1_073_741_824
    }

    private func requestJSON(path: String, token: String) async throws -> Any {
        let url = baseURL.appendingPathComponent(path)
        var retries = 0

        while true {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw AppError.invalidResponse
                }

                if (200..<300).contains(http.statusCode) {
                    return try JSONSerialization.jsonObject(with: data)
                }

                if shouldRetry(statusCode: http.statusCode), retries < 3 {
                    retries += 1
                    try await Task.sleep(nanoseconds: UInt64(pow(2.0, Double(retries))) * 500_000_000)
                    continue
                }

                let message = String(data: data, encoding: .utf8) ?? "unknown"
                throw AppError.apiError(statusCode: http.statusCode, message: message)
            } catch {
                if retries < 3 {
                    retries += 1
                    try await Task.sleep(nanoseconds: UInt64(pow(2.0, Double(retries))) * 500_000_000)
                    continue
                }
                throw error
            }
        }
    }

    private func shouldRetry(statusCode: Int) -> Bool {
        statusCode == 429 || (500...599).contains(statusCode)
    }

    private func sumBandwidthBytesFromRoot(_ root: Any) throws -> Double {
        guard let dict = root as? [String: Any] else {
            throw AppError.decodeError("带宽响应结构异常")
        }

        if let direct = sumIfLeafBandwidth(dict), direct > 0 {
            return direct
        }

        if let bandwidth = dict["bandwidth"] as? [String: Any] {
            return bandwidth.values.reduce(0.0) { partial, item in
                partial + (sumIfLeafBandwidth(item as? [String: Any] ?? [:]) ?? 0)
            }
        }

        if let history = dict["bandwidth_history"] as? [[String: Any]] {
            return history.reduce(0.0) { partial, row in
                partial + (sumIfLeafBandwidth(row) ?? 0)
            }
        }

        throw AppError.decodeError("未找到可聚合的带宽明细")
    }

    private func sumIfLeafBandwidth(_ dict: [String: Any]) -> Double? {
        let incoming = asDouble(dict["incoming_bytes"]) ?? asDouble(dict["incoming"])
        let outgoing = asDouble(dict["outgoing_bytes"]) ?? asDouble(dict["outgoing"])
        if incoming == nil && outgoing == nil {
            return nil
        }
        return (incoming ?? 0) + (outgoing ?? 0)
    }

    private func asDouble(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    private func parseISODate(_ value: Any?) -> Date? {
        guard let string = value as? String else { return nil }
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) {
            return date
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: string)
    }
}
