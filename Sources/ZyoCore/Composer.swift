import Foundation

public enum Direction: CaseIterable, Sendable {
    case chineseToForeign
    case foreignToChinese
}

public enum Focus: Equatable, Sendable {
    case candidates
    case translation
}

public enum Key: Equatable, Sendable {
    case character(Character)
    case space, backspace, enter, tab, shiftTab, up, down, left, right, escape
    /// =：展开或收起候选网格
    case expand
    /// +：展开网格时把光标移到下一行（搜狗习惯）
    case nextRow
}

/// 展开网格里的候选；page 与 index 用于回到 rime 对应页再选中
public struct CandidateSlot: Equatable, Sendable {
    public let title: String
    public let page: Int
    public let index: Int

    public init(title: String, page: Int, index: Int) {
        self.title = title
        self.page = page
        self.index = index
    }
}

public enum ComposerAction: Equatable, Sendable {
    case passThrough
    case update
    case commit(String)
    /// 译文可能尚未就绪，由调用方决定等待还是立即提交。
    case commitTranslation
    case cancel
}

public enum TranslationState: Equatable, Sendable {
    case none
    case done(source: String, text: String)
    case failed(source: String, message: String)
}

public struct EngineState: Equatable, Sendable {
    /// 用户实际敲下的按键（双拼时是双拼字母，不是 preedit 里的全拼）
    public var rawInput = ""
    public var preedit = ""
    /// 已确认的分段（preedit 中 sel_start 之前的部分）
    public var confirmedText = ""
    public var candidates: [String] = []
    public var highlightedIndex = 0
    public var isLastPage = true

    public init(
        rawInput: String = "",
        preedit: String = "",
        confirmedText: String = "",
        candidates: [String] = [],
        highlightedIndex: Int = 0,
        isLastPage: Bool = true
    ) {
        self.rawInput = rawInput
        self.preedit = preedit
        self.confirmedText = confirmedText
        self.candidates = candidates
        self.highlightedIndex = highlightedIndex
        self.isLastPage = isLastPage
    }

    public var isComposing: Bool { !preedit.isEmpty }
}

/// 拼音转换引擎（rime）的抽象，便于用假引擎测试 Composer。
public protocol ConversionEngine: AnyObject {
    var state: EngineState { get }
    /// 返回引擎是否消费了该按键
    func process(_ key: Key) -> Bool
    /// 取出并清空引擎产生的上屏文本
    func takeCommit() -> String?
    func selectCandidate(at index: Int)
    func highlightCandidate(at index: Int)
    func changePage(backward: Bool)
    /// 从当前页起向后收集最多 limit 个候选；返回后页位置与高亮保持不变
    func collectCandidates(limit: Int) -> [CandidateSlot]
    /// 跨页选中：先翻到第 page 页，再选其中第 index 个
    func selectCandidate(page: Int, index: Int)
    /// 强制结束输入，返回应上屏的文本
    func commitComposition() -> String?
    func clear()
}

/// 输入状态机。中→外模式由 ConversionEngine 提供候选；外→中模式唯一候选就是原始外语输入。
public struct Composer {
    public let direction: Direction
    private let engine: (any ConversionEngine)?
    private var foreignInput = ""
    /// 句子缓冲：选中的候选先攒在这里，不立即上屏，便于连续选词组成长句再整句翻译
    private var sentence = ""
    public var buffersSentence: Bool
    public private(set) var focus: Focus = .candidates
    public private(set) var translation: TranslationState = .none
    /// 流式译文还没输出完时不能上屏，否则会提交半句
    public private(set) var translationComplete = true
    /// 展开网格的候选（空表示收起）
    public private(set) var expandedSlots: [CandidateSlot] = []
    public private(set) var expandedHighlight = 0
    /// 展开网格每行几个
    public static let expandedColumns = 5
    /// 展开时最多收集多少个候选
    public static let expandedLimit = 20
    public var isExpanded: Bool { !expandedSlots.isEmpty }

    /// engine 为 nil 时为外→中模式
    public init(engine: (any ConversionEngine)? = nil, buffersSentence: Bool = false) {
        self.engine = engine
        self.buffersSentence = buffersSentence
        direction = engine == nil ? .foreignToChinese : .chineseToForeign
    }

    public var isComposing: Bool {
        guard let engine else { return !foreignInput.isEmpty }
        return engine.state.isComposing || !sentence.isEmpty
    }

    public var markedText: String {
        guard let engine else { return foreignInput }
        return sentence + engine.state.preedit
    }

    /// 原样按键，按 Caps Lock 时上屏（拼音模式下误打的英文单词可以这样直接出）
    public var rawInput: String {
        guard let engine else { return foreignInput }
        return sentence + engine.state.rawInput
    }

    /// 拼音已选完、只剩句子缓冲时，唯一候选就是整句
    public var candidates: [String] {
        if isExpanded { return expandedSlots.map(\.title) }
        if let engine {
            if engine.state.isComposing { return engine.state.candidates }
            return sentence.isEmpty ? [] : [sentence]
        }
        return foreignInput.isEmpty ? [] : [foreignInput]
    }

    public var highlightedIndex: Int {
        if isExpanded { return expandedHighlight }
        guard let engine, engine.state.isComposing else { return 0 }
        return engine.state.highlightedIndex
    }

    /// 待提交文本 = 句子缓冲 + 已确认分段 + 当前高亮候选，也是译文行翻译的对象。
    public var pendingText: String {
        guard let state = engine?.state else { return foreignInput }
        if isExpanded, expandedSlots.indices.contains(expandedHighlight) {
            return sentence + expandedSlots[expandedHighlight].title
        }
        guard state.isComposing else { return sentence }
        let highlighted = state.candidates.indices.contains(state.highlightedIndex)
            ? state.candidates[state.highlightedIndex] : ""
        return sentence + state.confirmedText + highlighted
    }

    public var freshTranslation: String? {
        if case let .done(source, text) = translation, source == pendingText { return text }
        return nil
    }

    public var freshTranslationError: String? {
        if case let .failed(source, message) = translation, source == pendingText { return message }
        return nil
    }

    public mutating func handle(_ key: Key) -> ComposerAction {
        guard let engine else { return handleForeign(key) }
        return handlePinyin(key, engine: engine)
    }

    public mutating func selectCandidate(at index: Int) -> ComposerAction {
        if isExpanded {
            guard expandedSlots.indices.contains(index), let engine else { return .update }
            expandedHighlight = index
            return selectExpandedSlot(engine)
        }
        guard let engine else {
            guard candidates.indices.contains(index) else { return .update }
            return .commit(candidates[index])
        }
        focus = .candidates
        guard engine.state.isComposing else {
            return sentence.isEmpty ? .update : .commit(sentence)
        }
        engine.selectCandidate(at: index)
        return afterEngine(engine, handled: true, wasComposing: true)
    }

    /// 系统要求结束输入（如点击别处）时应上屏的文本。
    public mutating func forceCommitText() -> String {
        guard let engine else { return foreignInput }
        return sentence + (engine.commitComposition() ?? "")
    }

    /// 异步翻译结果回来时调用；原文已变化的过期结果直接丢弃。`complete` 为 false 表示流式增量
    public mutating func applyTranslation(_ text: String, for source: String, complete: Bool = true) {
        guard source == pendingText else { return }
        translation = .done(source: source, text: text)
        translationComplete = complete
    }

    public mutating func applyTranslationFailure(_ message: String, for source: String) {
        guard source == pendingText else { return }
        translation = .failed(source: source, message: message)
    }

    public mutating func reset() {
        foreignInput = ""
        sentence = ""
        focus = .candidates
        translation = .none
        translationComplete = true
        expandedSlots = []
        expandedHighlight = 0
        engine?.clear()
    }

    // MARK: 中→外

    private mutating func handlePinyin(_ key: Key, engine: any ConversionEngine) -> ComposerAction {
        if focus == .translation {
            switch key {
            case .space, .enter:
                // 没有候选时待提交文本为空，提交译文会插入空串并丢掉输入
                return pendingText.isEmpty ? .update : .commitTranslation
            case .escape, .up, .shiftTab:
                focus = .candidates
                return .update
            case .tab, .down, .left, .right, .expand, .nextRow:
                return .update
            case .character, .backspace:
                focus = .candidates
            }
        }

        if !engine.state.isComposing, !sentence.isEmpty {
            return handleSentence(key, engine: engine)
        }

        if isExpanded {
            return handleExpanded(key, engine: engine)
        }

        // 空闲时全部交给 rime：字母开始输入，标点转成中文标点直接上屏
        guard engine.state.isComposing else {
            return afterEngine(engine, handled: engine.process(key), wasComposing: false)
        }

        switch key {
        case .tab, .down:
            focus = .translation
            return .update
        case .up, .shiftTab:
            return .update
        case .left:
            moveHighlight(engine, by: -1)
            return .update
        case .right:
            moveHighlight(engine, by: 1)
            return .update
        case .expand, .nextRow:
            expand(engine)
            return .update
        case .enter:
            // 回车始终上屏原始按键（拼音字母/英文），选中文用空格、数字或鼠标，符合常见输入法习惯
            let text = rawInput
            reset()
            return text.isEmpty ? .cancel : .commit(text)
        default:
            return afterEngine(engine, handled: engine.process(key), wasComposing: true)
        }
    }

    /// 拼音已选完、只剩句子缓冲时的按键
    private mutating func handleSentence(_ key: Key, engine: any ConversionEngine) -> ComposerAction {
        switch key {
        case .space, .enter:
            return .commit(sentence)
        case .backspace:
            sentence.removeLast()
            if sentence.isEmpty {
                reset()
                return .cancel
            }
            return .update
        case .escape:
            reset()
            return .cancel
        case .tab, .down:
            focus = .translation
            return .update
        case .up, .shiftTab, .left, .right, .expand, .nextRow:
            return .update
        case let .character(c):
            // 字母开始下一段拼音，标点由 rime 转换后追加；rime 不处理的字符（如数字）原样追加
            if !engine.process(key) {
                sentence.append(c)
                return .update
            }
            return afterEngine(engine, handled: true, wasComposing: false)
        }
    }

    // MARK: 展开网格

    private mutating func expand(_ engine: any ConversionEngine) {
        let slots = engine.collectCandidates(limit: Self.expandedLimit)
        guard slots.count > 1 else { return }
        expandedSlots = slots
        expandedHighlight = min(max(engine.state.highlightedIndex, 0), slots.count - 1)
    }

    private mutating func collapseExpanded() {
        expandedSlots = []
        expandedHighlight = 0
    }

    private mutating func selectExpandedSlot(_ engine: any ConversionEngine) -> ComposerAction {
        guard expandedSlots.indices.contains(expandedHighlight) else { return .update }
        let slot = expandedSlots[expandedHighlight]
        collapseExpanded()
        focus = .candidates
        engine.selectCandidate(page: slot.page, index: slot.index)
        return afterEngine(engine, handled: true, wasComposing: true)
    }

    /// 已到最后一行时按 +：翻到下一批候选，保持在同一列
    private mutating func advanceExpandedBatch(_ engine: any ConversionEngine) -> ComposerAction {
        guard !engine.state.isLastPage else { return .update }
        let column = expandedHighlight % Self.expandedColumns
        engine.changePage(backward: false)
        let slots = engine.collectCandidates(limit: Self.expandedLimit)
        guard !slots.isEmpty else { return .update }
        expandedSlots = slots
        expandedHighlight = min(column, slots.count - 1)
        return .update
    }

    private mutating func handleExpanded(_ key: Key, engine: any ConversionEngine) -> ComposerAction {
        let columns = Self.expandedColumns
        switch key {
        case .escape:
            collapseExpanded()
            return .update
        case .left:
            expandedHighlight = max(expandedHighlight - 1, 0)
            return .update
        case .right:
            expandedHighlight = min(expandedHighlight + 1, expandedSlots.count - 1)
            return .update
        case .up:
            expandedHighlight = max(expandedHighlight - columns, 0)
            return .update
        case .down, .nextRow, .expand:
            // 系统把 shift+= 的 shift 剥掉了，+ 与 = 无法区分：展开状态下统一当「下移一行」
            let next = expandedHighlight + columns
            guard next < expandedSlots.count else { return advanceExpandedBatch(engine) }
            expandedHighlight = next
            return .update
        case .space, .enter:
            return selectExpandedSlot(engine)
        case let .character(c) where c.isNumber:
            // 数字键选当前行，和搜狗展开页的编号一致
            let rowStart = expandedHighlight / columns * columns
            let target = rowStart + (Int(String(c)) ?? 0) - 1
            guard expandedSlots.indices.contains(target) else { return .update }
            expandedHighlight = target
            return selectExpandedSlot(engine)
        default:
            // 其他按键先收起网格，再按普通输入处理（字母继续打字）
            collapseExpanded()
            return handlePinyin(key, engine: engine)
        }
    }

    private func moveHighlight(_ engine: any ConversionEngine, by offset: Int) {
        let state = engine.state
        let target = state.highlightedIndex + offset
        if target < 0 {
            engine.changePage(backward: true)
            engine.highlightCandidate(at: engine.state.candidates.count - 1)
        } else if target >= state.candidates.count {
            guard !state.isLastPage else { return }
            engine.changePage(backward: false)
            engine.highlightCandidate(at: 0)
        } else {
            engine.highlightCandidate(at: target)
        }
    }

    private mutating func afterEngine(
        _ engine: any ConversionEngine, handled: Bool, wasComposing: Bool
    ) -> ComposerAction {
        if let text = engine.takeCommit() {
            // 空闲时直接上屏的标点不进缓冲，否则单打一个标点也要再按空格
            guard buffersSentence, wasComposing || !sentence.isEmpty else { return .commit(text) }
            sentence += text
        }
        if isComposing {
            return .update
        }
        // 输入中途结束（如重新部署丢了 session）时也要清掉 marked text，按键不能再交给 App
        return handled || wasComposing ? .cancel : .passThrough
    }

    // MARK: 外→中

    private mutating func handleForeign(_ key: Key) -> ComposerAction {
        guard isComposing else {
            if case let .character(c) = key, c.isASCII, c.isLetter {
                foreignInput.append(c)
                return .update
            }
            return .passThrough
        }

        switch key {
        case .expand, .nextRow:
            return .passThrough
        case let .character(c):
            foreignInput.append(c)
            focus = .candidates
            return .update
        case .space:
            if focus == .translation { return .commitTranslation }
            foreignInput.append(" ")
            return .update
        case .backspace:
            foreignInput.removeLast()
            focus = .candidates
            if foreignInput.isEmpty {
                reset()
                return .cancel
            }
            return .update
        case .enter:
            return focus == .translation ? .commitTranslation : .commit(pendingText)
        case .tab, .down:
            focus = .translation
            return .update
        case .shiftTab, .up:
            focus = .candidates
            return .update
        case .escape:
            if focus == .translation {
                focus = .candidates
                return .update
            }
            reset()
            return .cancel
        case .left, .right:
            return .update
        }
    }
}
