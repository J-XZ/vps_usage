import Foundation
import Security

final class ConfigStore {
    private let defaults = UserDefaults.standard
    private let service = "com.xz.vpsusage"
    private let tokenAccount = "vultr-api-token"

    func load() -> AppConfig {
        let token = loadToken() ?? ""
        let instanceID = defaults.string(forKey: "instance_id") ?? ""
        let interval = defaults.integer(forKey: "refresh_interval_minutes")
        let refresh = interval > 0 ? interval : 10
        return AppConfig(apiToken: token, instanceID: instanceID, refreshIntervalMinutes: refresh)
    }

    func save(_ config: AppConfig) throws {
        defaults.set(config.instanceID, forKey: "instance_id")
        defaults.set(max(config.refreshIntervalMinutes, 1), forKey: "refresh_interval_minutes")
        try saveToken(config.apiToken)
    }

    private func saveToken(_ token: String) throws {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: tokenAccount
        ]

        SecItemDelete(query as CFDictionary)
        var updated = query
        updated[kSecValueData as String] = data

        let status = SecItemAdd(updated as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw AppError.installError("无法写入 Keychain，状态码: \(status)")
        }
    }

    private func loadToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: tokenAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
