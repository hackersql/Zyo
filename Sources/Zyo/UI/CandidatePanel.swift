import AppKit
import ZyoCore

struct CandidatePanelModel {
    var candidates: [String] = []
    var highlightedIndex = 0
    var focus: Focus = .candidates
    var translation = ""
    var translationDimmed = true
    /// 提示（flash）左侧的 SF Symbol 名，只在提示时设置
    var symbol: String?
    /// 只显示图标的提示里，代替 SF Symbol 画的单个字（如「中」「英」）
    var badge: String?
    /// 提示（flash）不响应悬停和点击
    var interactive = true
    /// 搜狗式多行选词页
    var expanded = false
}

/// 全局唯一的候选窗，不抢焦点；点击通过回调交给当前激活的 InputController。
final class CandidatePanel {
    static let shared = CandidatePanel()

    var onSelectCandidate: ((Int) -> Void)?
    var onCommitTranslation: (() -> Void)?

    private let panel: NSPanel
    /// macOS 12 没有 NSGlassEffectView；毛玻璃的 behindWindow 合成裁不出圆角，还容易和子视图尺寸对不上，
    /// 所以用带圆角的 layer 背景，尺寸完全由窗口决定
    private let background = BubbleView()
    private let view = CandidateView()
    private var flashHideTask: Task<Void, Never>?

    private init() {
        panel = NSPanel(
            contentRect: .zero,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: true
        )
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        background.addSubview(view)
        panel.contentView = background

        view.onSelectCandidate = { [weak self] in self?.onSelectCandidate?($0) }
        view.onCommitTranslation = { [weak self] in self?.onCommitTranslation?() }
    }

    func show(_ model: CandidatePanelModel, cursorRect: NSRect) {
        flashHideTask?.cancel()
        view.model = model
        let size = view.contentSize
        let anchor = cursorRect == .zero ? NSRect(origin: NSEvent.mouseLocation, size: .zero) : cursorRect
        let screen = NSScreen.screens.first { $0.frame.contains(anchor.origin) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero

        var origin = NSPoint(x: anchor.minX, y: anchor.minY - size.height - 4)
        if origin.y < visible.minY {
            origin.y = min(anchor.maxY + 4, visible.maxY - size.height)
        }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)

        background.cornerRadius = view.cornerRadius
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        // 窗口尺寸定下来之后再排版，避免 autoresizing 按旧尺寸算错、把译文裁掉
        background.layoutSubtreeIfNeeded()
        panel.invalidateShadow()
        panel.orderFrontRegardless()
    }

    func hide() {
        flashHideTask?.cancel()
        panel.orderOut(nil)
    }

    /// 短暂显示一条提示（如切换方向、词库部署中），1 秒后自动隐藏；`message` 为空时只显示图标
    func flash(_ message: String = "", symbol: String? = nil, badge: String? = nil, cursorRect: NSRect) {
        // 提示不可点击；不清掉的话会调到上一次输入的回调，点击时发出提示音
        onSelectCandidate = nil
        onCommitTranslation = nil
        show(
            CandidatePanelModel(
                translation: message, translationDimmed: false, symbol: symbol, badge: badge, interactive: false
            ),
            cursorRect: cursorRect
        )
        flashHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.panel.orderOut(nil)
        }
    }
}

private final class CandidateView: NSView {
    enum Target: Equatable {
        case candidate(Int)
        case translation
    }

    var onSelectCandidate: ((Int) -> Void)?
    var onCommitTranslation: (() -> Void)?

    var model = CandidatePanelModel() {
        didSet {
            // 鼠标停在原处时切到提示，旧的悬停高亮不能留着
            if !model.interactive { hovered = nil }
            relayout()
            needsDisplay = true
        }
    }

    private(set) var contentSize: NSSize = .zero
    private(set) var cornerRadius: CGFloat = 0
    private var candidateRects: [NSRect] = []
    private var translationRect: NSRect = .zero
    private var hovered: Target? {
        didSet { if hovered != oldValue { needsDisplay = true } }
    }

    /// 候选窗大小设置的缩放倍数，每次 relayout 时重新读取，下次输入即生效
    private var scale: CGFloat = 1
    private func scaled(_ value: CGFloat) -> CGFloat { (value * scale).rounded() }

    private var padding: CGFloat { scaled(6) }
    private var itemPadX: CGFloat { scaled(9) }
    private var itemPadY: CGFloat { scaled(3) }
    /// 两行时窗口的圆角；只有一行时做成胶囊形
    private var multiRowCornerRadius: CGFloat { scaled(12) }
    /// 候选行与译文行之间分隔线上下各留的间距
    private var separatorGap: CGFloat { scaled(2) }
    private var maxTranslationWidth: CGFloat { scaled(520) }
    private var candidateFont: NSFont { .systemFont(ofSize: scaled(16)) }
    private var indexFont: NSFont { .monospacedDigitSystemFont(ofSize: scaled(11), weight: .regular) }
    private var indexGap: CGFloat { scaled(4) }
    private var translationFont: NSFont { .systemFont(ofSize: scaled(13)) }
    private var flashFont: NSFont { .systemFont(ofSize: scaled(15), weight: .medium) }
    private var symbolGap: CGFloat { scaled(6) }
    private var separatorY: CGFloat?
    private var symbolImage: NSImage?

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: 布局

    private func candidateString(_ index: Int, active: Bool, showIndex: Bool = true) -> NSAttributedString {
        // 隐藏编号时用透明色而不是删掉，保持各行文字左对齐（和搜狗展开页一致）
        let numberColor: NSColor = active ? indexColor : (showIndex ? .secondaryLabelColor : .clear)
        let text = NSMutableAttributedString(
            string: "\(index + 1)",
            attributes: [
                .font: indexFont,
                .foregroundColor: numberColor,
                .kern: indexGap,
            ]
        )
        text.append(NSAttributedString(
            string: model.candidates[index],
            attributes: [.font: candidateFont, .foregroundColor: active ? titleColor : NSColor.labelColor]
        ))
        return text
    }

    /// 展开页沿用搜狗的「淡粉底 + 红字编号」，单行时仍是主色胶囊 + 白字
    private var indexColor: NSColor { model.expanded ? .systemRed : NSColor.white.withAlphaComponent(0.8) }
    private var titleColor: NSColor { model.expanded ? .labelColor : .white }

    private func translationString() -> NSAttributedString {
        let active = model.focus == .translation
        let color: NSColor = active ? .white : (model.translationDimmed ? .secondaryLabelColor : .labelColor)
        let font = model.symbol == nil && model.badge == nil ? translationFont : flashFont
        return NSAttributedString(string: model.translation, attributes: [.font: font, .foregroundColor: color])
    }

    private func relayout() {
        scale = CGFloat(Preferences.candidateScale)
        candidateRects = []
        var x = padding
        var rowHeight: CGFloat = 0
        if model.expanded, !model.candidates.isEmpty {
            let columns = 5
            var cellWidth: CGFloat = 0
            var cellHeight: CGFloat = 0
            for index in model.candidates.indices {
                let size = candidateString(index, active: false).size()
                cellWidth = max(cellWidth, ceil(size.width))
                cellHeight = max(cellHeight, ceil(size.height))
            }
            let itemWidth = cellWidth + itemPadX * 2
            let itemHeight = cellHeight + itemPadY * 2 + 2
            for index in model.candidates.indices {
                let row = index / columns
                let column = index % columns
                candidateRects.append(NSRect(
                    x: padding + CGFloat(column) * itemWidth,
                    y: padding + CGFloat(row) * itemHeight,
                    width: itemWidth,
                    height: itemHeight
                ))
                rowHeight = max(rowHeight, itemHeight)
            }
            x = padding + CGFloat(min(model.candidates.count, columns)) * itemWidth
        } else {
            for index in model.candidates.indices {
                let size = candidateString(index, active: false).size()
                let rect = NSRect(x: x, y: padding, width: ceil(size.width) + itemPadX * 2, height: ceil(size.height) + itemPadY * 2)
                candidateRects.append(rect)
                x = rect.maxX
                rowHeight = max(rowHeight, rect.height)
            }
        }

        let candidateRowWidth = x - padding
        let translation = translationString()
        let textWidth = max(candidateRowWidth - itemPadX * 2, min(ceil(translation.size().width), maxTranslationWidth))
        let bounds = translation.boundingRect(
            with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        symbolImage = model.badge.map { Self.badgeImage($0, size: scaled(16)) } ?? model.symbol
            .flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: scaled(15), weight: .medium)
                    .applying(.init(paletteColors: [.controlAccentColor]))
            )
        let gap = model.translation.isEmpty ? 0 : symbolGap
        let symbolWidth = symbolImage.map { ceil($0.size.width) + gap } ?? 0
        let textHeight = max(ceil(bounds.height), ceil(symbolImage?.size.height ?? 0))
        // 只有图标时做成正圆
        let rowWidth = max(symbolWidth + textWidth + itemPadX * 2, textHeight + itemPadY * 2)
        // 只有提示文字（flash）时没有候选行，也就不画分隔线
        separatorY = candidateRects.map(\.maxY).max().map { $0 + separatorGap }
        translationRect = NSRect(
            x: padding,
            y: separatorY.map { $0 + 1 + separatorGap } ?? padding,
            width: rowWidth,
            height: textHeight + itemPadY * 2
        )
        // 文字比候选行窄时，译文行与候选行同宽，高亮才能左右对齐
        translationRect.size.width = max(translationRect.width, candidateRowWidth)
        contentSize = NSSize(width: translationRect.width + padding * 2, height: translationRect.maxY + padding)
        cornerRadius = separatorY == nil ? contentSize.height / 2 : multiRowCornerRadius
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        for (index, rect) in candidateRects.enumerated() {
            let highlighted = index == model.highlightedIndex
            let active = highlighted && model.focus == .candidates
            if highlighted {
                let fill: NSColor
                if !active {
                    fill = NSColor.unemphasizedSelectedContentBackgroundColor
                } else if model.expanded {
                    fill = NSColor.systemRed.withAlphaComponent(0.1)
                } else {
                    fill = NSColor.controlAccentColor
                }
                fill.setFill()
                capsule(rect).fill()
            } else if hovered == .candidate(index) {
                NSColor.labelColor.withAlphaComponent(0.08).setFill()
                capsule(rect).fill()
            }
            let showIndex = !model.expanded || (index / 5) == (model.highlightedIndex / 5)
            candidateString(index, active: active, showIndex: showIndex)
                .draw(at: NSPoint(x: rect.minX + itemPadX, y: rect.minY + itemPadY))
        }

        if let separatorY {
            NSColor.labelColor.withAlphaComponent(0.12).setFill()
            NSRect(
                x: padding + itemPadX, y: separatorY,
                width: bounds.width - (padding + itemPadX) * 2, height: 1
            ).fill()
        }

        if model.focus == .translation {
            NSColor.controlAccentColor.setFill()
            capsule(translationRect).fill()
        } else if hovered == .translation {
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            capsule(translationRect).fill()
        }
        var textRect = translationRect.insetBy(dx: itemPadX, dy: itemPadY)
        if let symbolImage {
            let size = symbolImage.size
            let x = model.translation.isEmpty ? translationRect.midX - size.width / 2 : textRect.minX
            symbolImage.draw(in: NSRect(
                x: x, y: textRect.midY - size.height / 2, width: size.width, height: size.height
            ))
            textRect.origin.x += ceil(size.width) + symbolGap
            textRect.size.width -= ceil(size.width) + symbolGap
        }
        translationString().draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    /// 把单个字画成和 SF Symbol 同样大小、同样颜色的图标
    private static func badgeImage(_ text: String, size fontSize: CGFloat) -> NSImage {
        let string = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor.controlAccentColor,
        ])
        let size = string.size()
        return NSImage(size: NSSize(width: ceil(size.width), height: ceil(size.height)), flipped: false) { _ in
            string.draw(at: .zero)
            return true
        }
    }

    /// 单行时是胶囊形；译文折成多行时圆角封顶，避免变成椭圆
    private func capsule(_ rect: NSRect) -> NSBezierPath {
        let radius = min(rect.height / 2, scaled(14))
        return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }

    // MARK: 鼠标

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    private func target(at event: NSEvent) -> Target? {
        guard model.interactive else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        if let index = candidateRects.firstIndex(where: { $0.contains(point) }) {
            return .candidate(index)
        }
        return translationRect.contains(point) ? .translation : nil
    }

    override func mouseMoved(with event: NSEvent) {
        hovered = target(at: event)
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
    }

    override func mouseDown(with event: NSEvent) {
        switch target(at: event) {
        case let .candidate(index): onSelectCandidate?(index)
        case .translation: onCommitTranslation?()
        case nil: break
        }
    }
}

/// 候选窗底板：圆角 + 半透明底色。子视图始终铺满自身，避免窗口和子视图尺寸不同步把内容裁掉
private final class BubbleView: NSView {
    var cornerRadius: CGFloat = 0 {
        didSet { apply() }
    }

    override var isOpaque: Bool { false }

    override func layout() {
        super.layout()
        subviews.forEach { $0.frame = bounds }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        apply()
    }

    private func apply() {
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.98).cgColor
        needsLayout = true
    }
}
