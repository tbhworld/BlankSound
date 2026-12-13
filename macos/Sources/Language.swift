import Foundation

enum BSLanguage {
    static let key = "BlankSound.language"
    static var initial: String {
        if Bundle.main.bundleIdentifier == nil { return "ru" }
        return Locale.preferredLanguages.first?.hasPrefix("ru") == true ? "ru" : "en"
    }
    static var code: String { UserDefaults.standard.string(forKey:key) ?? initial }
    static let english: [String:String] = {
        guard let url = Bundle.main.url(forResource:"English",withExtension:"json"),
              let data = try? Data(contentsOf:url),
              let table = try? JSONDecoder().decode([String:String].self,from:data)
        else { return [:] }
        return table
    }()
}

// User-provided names and persisted enum raw values are never translated in storage.
func bsText(_ russian:String, _ english:String? = nil) -> String {
    if BSLanguage.code != "en" { return russian }
    return english ?? BSLanguage.english[russian] ?? russian
}
