import Foundation

/// Deterministic Chinese step title & shortcut capsule generator.
public enum CopyGenerator {

    /// Generates a concise Chinese step headline from gesture, role, label, and 1-based step index.
    public static func generateTitle(for event: SOPStepEvent) -> String {
        generateTitle(
            gesture: event.gesture,
            role: event.semantics.role,
            rawLabel: event.semantics.rawLabel,
            index: event.index,
            isSecureField: event.semantics.isSecureField
        )
    }

    public static func generateTitle(
        gesture: StepGesture,
        role: String,
        rawLabel: String,
        index: Int,
        isSecureField: Bool = false
    ) -> String {
        let cleaned = sanitizeLabel(rawLabel)
        let stepNum = max(index, 1)

        if isSecureField {
            if cleaned.isEmpty {
                return "输入密码内容"
            }
            return "输入「\(cleaned)」"
        }

        if cleaned.isEmpty {
            switch gesture {
            case .click:
                return "点击第 \(stepNum) 步位置"
            case .doubleClick:
                return "双击第 \(stepNum) 步位置"
            case .rightClick:
                return "右键第 \(stepNum) 步位置"
            case .drag:
                return "拖动第 \(stepNum) 步区域"
            }
        }

        let noun = roleNoun(for: role)
        let shouldAppendNoun = !noun.isEmpty && !cleaned.hasSuffix(noun)

        switch gesture {
        case .doubleClick:
            return shouldAppendNoun ? "双击「\(cleaned)」\(noun)" : "双击「\(cleaned)」"
        case .rightClick:
            return shouldAppendNoun ? "右键「\(cleaned)」\(noun)" : "右键「\(cleaned)」"
        case .drag:
            return "拖动「\(cleaned)」到目标位置"
        case .click:
            switch role {
            case "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox":
                return "输入「\(cleaned)」"
            case "AXCheckBox":
                return "勾选「\(cleaned)」"
            case "AXRadioButton":
                return "选择「\(cleaned)」"
            case "AXTab":
                return shouldAppendNoun ? "切换到「\(cleaned)」\(noun)" : "切换到「\(cleaned)」"
            case "AXPopUpButton":
                return "展开「\(cleaned)」选项"
            default:
                return shouldAppendNoun ? "点击「\(cleaned)」\(noun)" : "点击「\(cleaned)」"
            }
        }
    }

    /// Formats modifier / shortcut symbols into a clean capsule string, e.g. `⌘ + S`.
    public static func formatShortcutCapsule(_ modifiers: [String]) -> String? {
        let filtered = modifiers
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !filtered.isEmpty else { return nil }
        return filtered.joined(separator: " + ")
    }

    /// Formats step progress counter, e.g. `01 / 04`.
    public static func formatStepCounter(index: Int, total: Int) -> String {
        let current = String(format: "%02d", max(index, 1))
        let count = String(format: "%02d", max(total, max(index, 1)))
        return "\(current) / \(count)"
    }

    private static func sanitizeLabel(_ raw: String) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard collapsed.count > 24 else { return collapsed }
        let idx = collapsed.index(collapsed.startIndex, offsetBy: 24)
        return String(collapsed[..<idx]) + "…"
    }

    private static func roleNoun(for role: String) -> String {
        switch role {
        case "AXButton": return "按钮"
        case "AXMenuItem": return "菜单项"
        case "AXTab": return "标签页"
        case "AXLink": return "链接"
        case "AXRow", "AXCell": return "列表项"
        case "AXCheckBox": return "复选框"
        case "AXPopUpButton", "AXComboBox": return "下拉项"
        case "AXTextField", "AXTextArea", "AXSecureTextField": return "输入框"
        default: return ""
        }
    }
}
