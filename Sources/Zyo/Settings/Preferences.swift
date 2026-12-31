import Foundation
import ZyoCore

struct PinyinScheme {
    let id: String
    let name: String
}

struct CandidateSize {
    let id: String
    let name: String
    /// 相对「标准」（候选 16pt、译文 13pt）的缩放倍数
    let scale: Double
}

enum Preferences {
    /// 第一个为默认方案
    static let schemes: [PinyinScheme] = [
        PinyinScheme(id: "rime_ice", name: "全拼"),
        PinyinScheme(id: "double_pinyin_flypy", name: "小鹤双拼"),
        PinyinScheme(id: "double_pinyin_mspy", name: "微软双拼"),
        PinyinScheme(id: "double_pinyin", name: "自然码双拼"),
        PinyinScheme(id: "wubi86_jidian", name: "五笔 86"),
        PinyinScheme(id: "wubi98", name: "五笔 98"),
        PinyinScheme(id: "wubi06", name: "新世纪五笔"),
    ]

    /// 翻译目标语言列表（键为 BCP-47 语言码）
    static let latinLanguages = ["en", "de", "fr", "es", "it", "pt", "nl", "pl", "tr", "id", "vi"]
    /// 键盘打不出这些语言的原文，所以只支持中文→外语；外语→中文方向回退为英语→中文
    static let nonLatinLanguages = ["ja", "ko", "ru", "uk", "ar", "th", "hi"]
    static let foreignLanguages = latinLanguages + nonLatinLanguages

    static let candidateSizes: [CandidateSize] = [
        CandidateSize(id: "standard", name: "标准", scale: 1),
        CandidateSize(id: "large", name: "大", scale: 1.25),
        CandidateSize(id: "xlarge", name: "特大", scale: 1.5),
    ]
    static let defaultCandidateSizeID = "standard"

    private static let schemeKey = "pinyinScheme"
    private static let candidateSizeKey = "candidateSize"
    private static let foreignLanguageKey = "foreignLanguage"
    private static let buffersSentenceKey = "buffersSentence"
    private static let dictionaryUpdatedAtKey = "dictionaryUpdatedAt"
    private static let dictionaryDigestKey = "dictionaryDigest"
    private static let dictionaryLastCheckKey = "dictionaryLastCheck"
    private static let translatorEndpointKey = "translatorEndpoint"
    private static let translatorModelKey = "translatorModel"
    private static let translatorAPIKeyKey = "translatorAPIKey"

    /// 本地翻译服务的地址（OpenAI 兼容接口，如 llama.cpp 的 llama-server、DeepSeek）
    static var translatorEndpoint: String {
        get {
            let stored = UserDefaults.standard.string(forKey: translatorEndpointKey)?.trimmingCharacters(in: .whitespaces)
                ?? ""
            return stored.isEmpty ? "http://127.0.0.1:8080" : stored
        }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: translatorEndpointKey) }
    }

    /// 留空表示从 /v1/models 自动探测
    static var translatorModel: String {
        get { UserDefaults.standard.string(forKey: translatorModelKey) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: translatorModelKey) }
    }

    /// 外部服务（DeepSeek 等）的 API Key，本地服务留空。
    /// 同时写 Keychain 和 0600 权限的文件：本地构建是 ad-hoc 签名，每次重编译签名都会变，
    /// Keychain 的访问控制随之失效，文件副本保证 Key 不会因此丢失
    static var translatorAPIKey: String {
        get {
            // 旧版本存在 UserDefaults 里的 Key 迁移一次后删掉
            if let legacy = UserDefaults.standard.string(forKey: translatorAPIKeyKey), !legacy.isEmpty {
                translatorAPIKey = legacy
                return legacy
            }
            if let stored = readAPIKeyFile(), !stored.isEmpty { return stored }
            if let stored = Keychain.string(for: translatorAPIKeyKey), !stored.isEmpty {
                writeAPIKeyFile(stored)
                return stored
            }
            return ""
        }
        set {
            let value = newValue.trimmingCharacters(in: .whitespaces)
            Keychain.set(value, for: translatorAPIKeyKey)
            writeAPIKeyFile(value)
            UserDefaults.standard.removeObject(forKey: translatorAPIKeyKey)
        }
    }

    private static var apiKeyFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Zyo", isDirectory: true)
            .appendingPathComponent("api-key")
    }

    private static func readAPIKeyFile() -> String? {
        guard let url = apiKeyFileURL, let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func writeAPIKeyFile(_ value: String) {
        guard let url = apiKeyFileURL else { return }
        if value.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try? Data(value.utf8).write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// 已下载词典的版本（nightly 资源的更新时间）；nil 表示使用 App 自带词典
    static var dictionaryUpdatedAt: Date? {
        get { UserDefaults.standard.object(forKey: dictionaryUpdatedAtKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: dictionaryUpdatedAtKey) }
    }

    static var dictionaryDigest: String? {
        get { UserDefaults.standard.string(forKey: dictionaryDigestKey) }
        set { UserDefaults.standard.set(newValue, forKey: dictionaryDigestKey) }
    }

    static var dictionaryLastCheck: Date? {
        get { UserDefaults.standard.object(forKey: dictionaryLastCheckKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: dictionaryLastCheckKey) }
    }

    /// 选词后先攒成整句再上屏。默认关闭：关闭时按空格一次就上屏，与常见输入法一致
    static var buffersSentence: Bool {
        get { UserDefaults.standard.object(forKey: buffersSentenceKey) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: buffersSentenceKey) }
    }

    static var candidateSizeID: String {
        get {
            guard let stored = UserDefaults.standard.string(forKey: candidateSizeKey),
                  candidateSizes.contains(where: { $0.id == stored }) else { return defaultCandidateSizeID }
            return stored
        }
        set { UserDefaults.standard.set(newValue, forKey: candidateSizeKey) }
    }

    static var candidateScale: Double {
        candidateSizes.first { $0.id == candidateSizeID }?.scale ?? 1
    }

    static var foreignLanguage: String {
        get {
            guard let stored = UserDefaults.standard.string(forKey: foreignLanguageKey),
                  foreignLanguages.contains(stored) else { return foreignLanguages[0] }
            return stored
        }
        set { UserDefaults.standard.set(newValue, forKey: foreignLanguageKey) }
    }

    /// 外语→中文方向实际使用的源语言
    static func inputLanguage(for foreign: String) -> String {
        latinLanguages.contains(foreign) ? foreign : "en"
    }

    static func languageName(_ code: String) -> String {
        Locale(identifier: "zh-Hans").localizedString(forLanguageCode: code) ?? code
    }

    static var schemeID: String {
        get {
            guard let stored = UserDefaults.standard.string(forKey: schemeKey),
                  schemes.contains(where: { $0.id == stored }) else { return schemes[0].id }
            return stored
        }
        set { UserDefaults.standard.set(newValue, forKey: schemeKey) }
    }
}

extension Direction {
    var label: String {
        let foreign = Preferences.foreignLanguage
        switch self {
        case .chineseToForeign: return "中文 → \(Preferences.languageName(foreign))"
        case .foreignToChinese:
            return "\(Preferences.languageName(Preferences.inputLanguage(for: foreign))) → 中文"
        }
    }
}
