import Foundation
import ZyoCore

enum TranslatorError: LocalizedError {
    case serviceUnavailable
    case missingKey
    case unauthorized
    case httpStatus(Int)
    case invalidResponse
    case network(Int)

    var errorDescription: String? {
        switch self {
        case .serviceUnavailable: return "连接失败 · 检查服务地址和网络"
        case .missingKey: return "未读到 API Key，请重新填写"
        case .unauthorized: return "API Key 无效"
        case let .httpStatus(code): return "服务返回 \(code)"
        case .invalidResponse: return "服务返回内容无法解析"
        case let .network(code): return "网络错误 \(code)"
        }
    }
}

/// 本地离线翻译：调用 OpenAI 兼容接口（如 llama.cpp 的 llama-server）的 /v1/chat/completions。
/// 服务地址读自 Preferences.translatorEndpoint，模型名自动从 /v1/models 探测。
final class LocalTranslator: Translating {
    static let shared = LocalTranslator()

    /// 缓存和模型名会被翻译任务（后台线程）和主线程同时访问，统一加锁
    private let lock = NSLock()
    private var cache = TranslationCache()
    /// 自动探测到的模型名，记住它属于哪个地址，换服务后会重新探测
    private var detectedModel: (endpoint: String, model: String)?

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    func cachedTranslation(_ text: String, direction: Direction) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return cache.value(for: Self.normalized(text), pair: Self.pairKey(for: direction))
    }

    func translate(_ text: String, direction: Direction) async throws -> String {
        let trimmed = Self.normalized(text)
        guard !trimmed.isEmpty else { return "" }
        let pair = Self.pairKey(for: direction)
        let translated = Self.clean(try await request(trimmed, direction: direction))
        lock.lock()
        cache.insert(translated, for: trimmed, pair: pair)
        lock.unlock()
        return translated
    }

    /// 设置窗口用：真的发一次小请求，确认地址、Key、模型都能用，返回模型名
    func probe() async throws -> String {
        log.info(
            "探测翻译服务 endpoint=\(Preferences.translatorEndpoint, privacy: .public) key长度=\(Preferences.translatorAPIKey.count)"
        )
        let model = try await resolveModel()
        guard let url = Self.url("/v1/chat/completions") else { throw TranslatorError.serviceUnavailable }
        let body = ChatRequest(
            model: model,
            messages: [Message(role: "user", content: "ping")],
            temperature: 0,
            max_tokens: 8,
            stream: false,
            chat_template_kwargs: Self.isLocalEndpoint ? .init(enable_thinking: false) : nil,
            thinking: Self.thinkingArg
        )
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        _ = try await send(request)
        return model
    }

    // MARK: 请求

    private struct Message: Codable {
        let role: String
        let content: String
    }

    private struct ChatRequest: Encodable {
        struct TemplateArgs: Encodable {
            /// Qwen3 等模型默认会先输出思考过程，翻译场景直接关掉
            let enable_thinking: Bool
        }

        let model: String
        let messages: [Message]
        let temperature: Double
        let max_tokens: Int
        let stream: Bool
        /// llama.cpp 专有参数，外部服务（DeepSeek 等）不认，所以只在本地地址时带
        let chat_template_kwargs: TemplateArgs?
        /// DeepSeek 的思考开关：关掉后译文立刻开始流式输出，不必等思考过程
        var thinking: Thinking?
    }

    private struct Thinking: Encodable {
        let type: String
    }

    private struct ChatResponse: Decodable {
        struct Choice: Decodable {
            let message: Message
        }

        let choices: [Choice]
    }

    /// llama.cpp 不同版本 /v1/models 的返回结构不同：{"data":[{"id":…}]} 或 {"models":[{"name":…}]}
    private struct ModelList: Decodable {
        struct Entry: Decodable {
            let id: String?
            let name: String?
            let model: String?
        }

        let data: [Entry]?
        let models: [Entry]?

        var identifiers: [String] {
            ((data ?? []) + (models ?? [])).compactMap { $0.id ?? $0.name ?? $0.model }
        }
    }

    private func request(_ text: String, direction: Direction) async throws -> String {
        guard let url = Self.url("/v1/chat/completions") else { throw TranslatorError.serviceUnavailable }
        let target = Self.targetLanguage(for: direction)
        let body = ChatRequest(
            model: try await resolveModel(),
            messages: [
                Message(role: "system", content: Self.prompt(target: target.name)),
                Message(role: "user", content: text),
            ],
            temperature: 0,
            max_tokens: 512,
            stream: false,
            chat_template_kwargs: Self.isLocalEndpoint ? .init(enable_thinking: false) : nil,
            thinking: Self.thinkingArg
        )
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await send(request)
        guard let content = try? JSONDecoder().decode(ChatResponse.self, from: data)
            .choices.first?.message.content, !content.isEmpty
        else { throw TranslatorError.invalidResponse }
        return content
    }

    /// 流式翻译：解析 SSE，边收边回调累计译文
    func translate(
        _ text: String, direction: Direction, onPartial: @escaping (String) -> Void
    ) async throws -> String {
        let trimmed = Self.normalized(text)
        guard !trimmed.isEmpty else { return "" }
        let pair = Self.pairKey(for: direction)
        let target = Self.targetLanguage(for: direction)
        guard let url = Self.url("/v1/chat/completions") else { throw TranslatorError.serviceUnavailable }
        let body = ChatRequest(
            model: try await resolveModel(),
            messages: [
                Message(role: "system", content: Self.prompt(target: target.name)),
                Message(role: "user", content: trimmed),
            ],
            temperature: 0,
            max_tokens: 512,
            stream: true,
            chat_template_kwargs: Self.isLocalEndpoint ? .init(enable_thinking: false) : nil,
            thinking: Self.thinkingArg
        )
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let key = Preferences.translatorAPIKey
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        } else if !Self.isLocalEndpoint {
            throw TranslatorError.missingKey
        }

        var accumulated = ""
        do {
            let (bytes, response) = try await session.bytes(for: request)
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 401 || http.statusCode == 403 { throw TranslatorError.unauthorized }
                guard (200..<300).contains(http.statusCode) else {
                    throw TranslatorError.httpStatus(http.statusCode)
                }
            }
            for try await line in bytes.lines {
                guard line.hasPrefix("data:") else { continue }
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                if payload == "[DONE]" { break }
                guard let data = payload.data(using: .utf8),
                      let chunk = try? JSONDecoder().decode(StreamChunk.self, from: data),
                      let delta = chunk.choices.first?.delta.content, !delta.isEmpty
                else { continue }
                accumulated += delta
                onPartial(Self.clean(accumulated))
            }
        } catch let error as TranslatorError {
            throw error
        } catch let error as URLError {
            if accumulated.isEmpty { throw TranslatorError.network(error.code.rawValue) }
        } catch {
            if accumulated.isEmpty { throw TranslatorError.serviceUnavailable }
        }

        let translated = Self.clean(accumulated)
        guard !translated.isEmpty else { throw TranslatorError.invalidResponse }
        lock.lock()
        cache.insert(translated, for: trimmed, pair: pair)
        lock.unlock()
        return translated
    }

    private struct StreamChunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable {
                let content: String?
            }

            let delta: Delta
        }

        let choices: [Choice]
    }

    /// 设置窗口用：列出服务端可用模型，供下拉选择
    func availableModels() async throws -> [String] {
        guard let url = Self.url("/v1/models") else { throw TranslatorError.serviceUnavailable }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let data = try await send(request)
        guard let list = try? JSONDecoder().decode(ModelList.self, from: data) else {
            throw TranslatorError.invalidResponse
        }
        return list.identifiers
    }

    private func resolveModel() async throws -> String {
        // 设置里填了模型名就直接用，外部服务的 /v1/models 未必可用
        let configured = Preferences.translatorModel
        if !configured.isEmpty { return configured }
        lock.lock()
        let cached = detectedModel?.endpoint == Preferences.translatorEndpoint ? detectedModel?.model : nil
        lock.unlock()
        if let cached { return cached }
        guard let url = Self.url("/v1/models") else { throw TranslatorError.serviceUnavailable }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let data = try await send(request)
        guard let id = (try? JSONDecoder().decode(ModelList.self, from: data))?.identifiers.first else {
            throw TranslatorError.invalidResponse
        }
        lock.lock()
        detectedModel = (Preferences.translatorEndpoint, id)
        lock.unlock()
        return id
    }

    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        let key = Preferences.translatorAPIKey
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        } else if !Self.isLocalEndpoint {
            // 外部服务没读到 Key 时直接说清楚，不要等 401 回来才报「无效」
            throw TranslatorError.missingKey
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            // 把 URLSession 的错误码带出来，便于判断是 DNS、TLS 还是超时
            log.error("翻译请求失败: \(error.code.rawValue, privacy: .public) \(error.localizedDescription, privacy: .public)")
            throw TranslatorError.network(error.code.rawValue)
        } catch {
            throw TranslatorError.serviceUnavailable
        }
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 || http.statusCode == 403 { throw TranslatorError.unauthorized }
            guard (200..<300).contains(http.statusCode) else {
                throw TranslatorError.httpStatus(http.statusCode)
            }
        }
        return data
    }

    /// DeepSeek 官方接口支持 thinking 开关，其他服务未必认，只在它的域名下发
    private static var thinkingArg: Thinking? {
        let host = URL(string: Preferences.translatorEndpoint)?.host?.lowercased() ?? ""
        return host.hasSuffix("deepseek.com") ? Thinking(type: "disabled") : nil
    }

    /// llama.cpp 专有参数只发给本机服务
    private static var isLocalEndpoint: Bool {
        guard let host = URL(string: Preferences.translatorEndpoint)?.host?.lowercased() else { return false }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    // MARK: 语言与文本

    private static func url(_ suffix: String) -> URL? {
        var base = Preferences.translatorEndpoint
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + suffix)
    }

    private static func prompt(target: String) -> String {
        """
        You are a translation engine. Translate the user's text into \(target). \
        Reply with the translation only — no explanations, no notes, no quotation marks, \
        no romanization. If the text is already in \(target), repeat it unchanged.
        """
    }

    static func targetLanguage(for direction: Direction) -> (code: String, name: String) {
        switch direction {
        case .chineseToForeign:
            let code = Preferences.foreignLanguage
            return (code, englishName(code))
        case .foreignToChinese:
            return ("zh-Hans", "Simplified Chinese")
        }
    }

    private static func englishName(_ code: String) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
    }

    private static func pairKey(for direction: Direction) -> String {
        switch direction {
        case .chineseToForeign: return "zh>\(Preferences.foreignLanguage)"
        case .foreignToChinese: return "\(Preferences.inputLanguage(for: Preferences.foreignLanguage))>zh"
        }
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces)
    }

    /// 模型偶尔会包一层引号或补一句说明，去掉首尾引号
    private static func clean(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for quote in ["\"", "“", "”", "「", "」"] {
            if result.hasPrefix(quote) && result.hasSuffix(quote) && result.count > quote.count * 2 {
                result = String(result.dropFirst(quote.count).dropLast(quote.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return result
    }
}
