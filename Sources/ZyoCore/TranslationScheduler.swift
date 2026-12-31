import Foundation

/// 翻译后端；默认使用本地翻译服务（LocalTranslator），测试里可换成假的
public protocol Translating: AnyObject {
    func cachedTranslation(_ text: String, direction: Direction) -> String?
    func translate(_ text: String, direction: Direction) async throws -> String
}

/// 支持流式输出的后端：边生成边回调累计译文，返回值仍是完整结果
public protocol StreamingTranslating: Translating {
    func translate(
        _ text: String, direction: Direction, onPartial: @escaping (String) -> Void
    ) async throws -> String
}

/// 翻译调度：缓存命中立即给结果，否则防抖后请求；原文变了取消在途请求、丢弃过期结果；
/// 要上屏译文但还没就绪时跳过剩余防抖，等结果回来，超时则放弃。结果写入 Composer 由调用方负责
public final class TranslationScheduler {
    public typealias Sleep = (TimeInterval) async throws -> Void

    /// 翻译结果。`cached` 为 true 时是在 `request` / `waitToCommit` 里同步给出的，调用方之后会自己渲染
    public var onResult: ((_ result: Result<String, Error>, _ source: String, _ cached: Bool) -> Void)?
    /// 流式增量译文；调用方只更新界面，不要据此上屏
    public var onPartial: ((_ text: String, _ source: String) -> Void)?
    /// 等译文上屏超时
    public var onCommitTimeout: (() -> Void)?

    /// 译文回来时调用方应直接上屏
    public private(set) var isWaitingToCommit = false

    private let translator: any Translating
    private let debounce: TimeInterval
    private let commitTimeout: TimeInterval
    private let sleep: Sleep
    private var task: Task<Void, Never>?
    private var requestedSource: String?
    /// 当前请求还在防抖等待中，尚未发给翻译后端
    private var debouncing = false
    private var commitTimeoutTask: Task<Void, Never>?
    /// 增量回调的节流时间戳，避免每个 token 都重排候选窗
    private var lastPartialAt: TimeInterval = 0

    /// 本地模型比系统翻译慢，默认超时放宽到 3 秒
    public init(
        translator: any Translating,
        debounce: TimeInterval = 0.15,
        commitTimeout: TimeInterval = 3,
        sleep: @escaping Sleep = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    ) {
        self.translator = translator
        self.debounce = debounce
        self.commitTimeout = commitTimeout
        self.sleep = sleep
    }

    /// 输入变化后调用；同一原文已在请求中就不重发
    public func request(_ source: String, direction: Direction) {
        // 没有可翻译的内容（如拼音没有候选）时译文行本就留空，不必请求
        guard !source.trimmingCharacters(in: .whitespaces).isEmpty else { return reset() }
        // 等译文期间输入变了，不能把新输入的译文自动上屏
        if source != requestedSource { cancelCommitWait() }
        schedule(source, direction: direction, immediate: false)
    }

    /// 要上屏译文但还没就绪：立即请求，结果回来时 `isWaitingToCommit` 为 true。
    /// `retry` 时即使同一原文也重新请求（上次失败了）
    public func waitToCommit(_ source: String, direction: Direction, retry: Bool) {
        if retry { requestedSource = nil }
        isWaitingToCommit = true
        commitTimeoutTask?.cancel()
        commitTimeoutTask = Task { @MainActor [weak self, sleep, commitTimeout] in
            try? await sleep(commitTimeout)
            guard !Task.isCancelled, let self, self.isWaitingToCommit else { return }
            self.isWaitingToCommit = false
            self.onCommitTimeout?()
        }
        schedule(source, direction: direction, immediate: true)
    }

    public func cancelCommitWait() {
        isWaitingToCommit = false
        commitTimeoutTask?.cancel()
        commitTimeoutTask = nil
    }

    public func reset() {
        task?.cancel()
        task = nil
        requestedSource = nil
        debouncing = false
        cancelCommitWait()
    }

    /// 增量结果由网络线程回调，统一跳回主线程并限流
    private func deliverPartial(_ text: String, source: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.requestedSource == source else { return }
            let now = Date().timeIntervalSince1970
            guard now - self.lastPartialAt > 0.05 else { return }
            self.lastPartialAt = now
            self.onPartial?(text, source)
        }
    }

    private func schedule(_ source: String, direction: Direction, immediate: Bool) {
        // 要立即提交时不能再等剩下的防抖时间
        guard source != requestedSource || (immediate && debouncing) else { return }
        requestedSource = source
        task?.cancel()
        debouncing = !immediate
        if let cached = translator.cachedTranslation(source, direction: direction) {
            task = nil
            debouncing = false
            onResult?(.success(cached), source, true)
            return
        }
        // 整个任务跑在主线程上：await 之后仍在主线程恢复，UI 和状态改动不需要额外跳线程
        task = Task { @MainActor [weak self, translator, debounce, sleep] in
            if !immediate {
                try? await sleep(debounce)
                guard !Task.isCancelled else { return }
                self?.debouncing = false
            }
            let result: Result<String, Error>
            do {
                if let streaming = translator as? StreamingTranslating {
                    result = .success(try await streaming.translate(source, direction: direction) { partial in
                        self?.deliverPartial(partial, source: source)
                    })
                } else {
                    result = .success(try await translator.translate(source, direction: direction))
                }
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled, let self else { return }
            self.onResult?(result, source, false)
        }
    }
}
