import Foundation
import FramingCore
import Security

/// Optional prompt-free asynchronous copy polisher configuration.
/// Non-sensitive preferences (`enabled`, `endpointURL`, `model`) live in `UserDefaults`;
/// `apiKey` is stored exclusively in macOS Keychain and NEVER serialized to `UserDefaults`.
public struct AIPolishConfig: Equatable, Sendable {
    public var enabled: Bool
    public var endpointURL: String
    public var apiKey: String
    public var model: String

    public init(
        enabled: Bool = false,
        endpointURL: String = "https://api.openai.com/v1/chat/completions",
        apiKey: String = "",
        model: String = "gpt-4o-mini"
    ) {
        self.enabled = enabled
        self.endpointURL = endpointURL
        self.apiKey = apiKey
        self.model = model
    }

    private struct StoredPreferences: Codable {
        var enabled: Bool
        var endpointURL: String
        var model: String
    }

    private static let defaultsKey = "com.sopfilm.aiPolishConfig"
    private static let keychainService = "com.sopfilm.app.ai-polish"
    private static let keychainAccount = "api-key"

    /// Validates that an endpoint URL uses `https://`, or `http://` strictly for local loopback
    /// (`localhost`, `127.0.0.1`, `::1`).
    public static func validatedEndpointURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              let url = components.url
        else {
            return nil
        }

        if scheme == "https" {
            return url
        }
        if scheme == "http" && (host == "localhost" || host == "127.0.0.1" || host == "::1") {
            return url
        }
        return nil
    }

    public static func isValidEndpointURL(_ raw: String) -> Bool {
        validatedEndpointURL(raw) != nil
    }

    public static func load() -> AIPolishConfig {
        let keyFromKeychain = KeychainStorage.readPassword(
            service: keychainService,
            account: keychainAccount
        ) ?? ""

        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let prefs = try? JSONDecoder().decode(StoredPreferences.self, from: data)
        else {
            return AIPolishConfig(apiKey: keyFromKeychain)
        }

        // Migrate away if a legacy build ever stored `apiKey` inside UserDefaults JSON.
        if let rawDict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let legacyKey = rawDict["apiKey"] as? String
        {
            if !legacyKey.isEmpty && keyFromKeychain.isEmpty {
                KeychainStorage.savePassword(legacyKey, service: keychainService, account: keychainAccount)
            }
            if let cleanData = try? JSONEncoder().encode(prefs) {
                UserDefaults.standard.set(cleanData, forKey: defaultsKey)
            }
        }

        let resolvedKey = KeychainStorage.readPassword(
            service: keychainService,
            account: keychainAccount
        ) ?? keyFromKeychain

        return AIPolishConfig(
            enabled: prefs.enabled,
            endpointURL: prefs.endpointURL,
            apiKey: resolvedKey,
            model: prefs.model
        )
    }

    public func save() {
        let prefs = StoredPreferences(
            enabled: enabled,
            endpointURL: endpointURL.trimmingCharacters(in: .whitespacesAndNewlines),
            model: model.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedKey.isEmpty {
            KeychainStorage.deletePassword(service: Self.keychainService, account: Self.keychainAccount)
        } else {
            KeychainStorage.savePassword(trimmedKey, service: Self.keychainService, account: Self.keychainAccount)
        }
    }
}

private enum KeychainStorage {
    static func savePassword(_ password: String, service: String, account: String) {
        let data = Data(password.utf8)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData] = data
            addQuery[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            _ = SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    static func readPassword(service: String, account: String) -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: kCFBooleanTrue as Any,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func deletePassword(service: String, account: String) {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        _ = SecItemDelete(query as CFDictionary)
    }
}

public enum AIPolishService {

    /// Polishes step titles asynchronously with zero user prompt required.
    /// Returns a map of `stepId -> polishedTitle`.
    public static func polishSteps(
        _ steps: [SOPStepEvent],
        config: AIPolishConfig
    ) async -> [UUID: String] {
        guard !steps.isEmpty else { return [:] }

        let trimmedKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.enabled,
           !trimmedKey.isEmpty,
           let url = AIPolishConfig.validatedEndpointURL(config.endpointURL)
        {
            if let remote = await polishViaRemoteAPI(steps: steps, url: url, apiKey: trimmedKey, model: config.model) {
                return remote
            }
        }

        // Fast deterministic local editorial polish fallback (adds clean action icons & natural phrasing).
        var result: [UUID: String] = [:]
        for step in steps {
            result[step.stepId] = localPolishTitle(for: step)
        }
        return result
    }

    private static func localPolishTitle(for step: SOPStepEvent) -> String {
        let base = step.resolvedTitle
        let icon: String
        switch step.gesture {
        case .doubleClick: icon = "⚡"
        case .rightClick: icon = "🧭"
        case .drag: icon = "↔️"
        case .click:
            if step.semantics.isSecureField {
                icon = "🔒"
            } else if step.semantics.role == "AXTextField" || step.semantics.role == "AXTextArea" {
                icon = "⌨️"
            } else if base.contains("导出") || base.contains("下载") {
                icon = "📤"
            } else if base.contains("发布") || base.contains("分享") || base.contains("提交") {
                icon = "🚀"
            } else if base.contains("新建") || base.contains("创建") || base.contains("添加") {
                icon = "✨"
            } else if base.contains("验证") || base.contains("保存") || base.contains("确认") {
                icon = "✅"
            } else {
                icon = "👆"
            }
        }

        if base.hasPrefix(icon) {
            return base
        }
        return "\(icon) \(base)"
    }

    private static func polishViaRemoteAPI(
        steps: [SOPStepEvent],
        url: URL,
        apiKey: String,
        model: String
    ) async -> [UUID: String]? {
        let summaryLines = steps.enumerated().map { idx, s in
            "\(idx + 1). app=\(s.windowContext.appName), gesture=\(s.gesture.rawValue), role=\(s.semantics.role), label=\(s.semantics.rawLabel), current=\(s.resolvedTitle)"
        }.joined(separator: "\n")

        let payload: [String: Any] = [
            "model": model.isEmpty ? "gpt-4o-mini" : model,
            "temperature": 0.3,
            "messages": [
                [
                    "role": "system",
                    "content": "你是 macOS 产品文档编辑。将每条操作步骤润色为 12 字以内简洁中文标题，前面可加 1 个恰当 emoji 图标。仅返回 JSON 字符串数组，顺序与输入严格一致，不要输出任何额外文字。"
                ],
                [
                    "role": "user",
                    "content": summaryLines
                ]
            ]
        ]

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = root["choices"] as? [[String: Any]],
                  let msg = choices.first?["message"] as? [String: Any],
                  let content = msg["content"] as? String
            else {
                return nil
            }

            let cleaned = content
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard let arrData = cleaned.data(using: .utf8),
                  let titles = try JSONSerialization.jsonObject(with: arrData) as? [String],
                  titles.count == steps.count
            else {
                return nil
            }

            var mapped: [UUID: String] = [:]
            for (step, title) in zip(steps, titles) {
                let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty {
                    mapped[step.stepId] = t
                }
            }
            return mapped
        } catch {
            return nil
        }
    }
}
