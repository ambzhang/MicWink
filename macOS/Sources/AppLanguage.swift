import Foundation

/// One language per launch, including background jobs, export and the WebKit view.
/// The preference lives outside the meeting store and can be set before onboarding.
enum AppLanguage {
    static let key = "MicWinkLanguage"
    static var selection: String {
        let value = UserDefaults.standard.string(forKey: key) ?? "system"
        return ["en", "zh"].contains(value) ? value : "system"
    }
    static func usesEnglish(_ choice: String, preferred: [String]) -> Bool {
        switch choice {
        case "zh": return false
        case "en": return true
        default:
            return preferred.first?.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first != "zh"
        }
    }
    static let english = usesEnglish(selection, preferred: Locale.preferredLanguages)
    static let locale = Locale(identifier: english ? "en_US" : "zh_CN")
}

func L(_ chinese: String, _ english: String) -> String {
    AppLanguage.english ? english : chinese
}
