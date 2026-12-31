import AppKit
import SwiftUI
import ZyoCore

final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        // 每次打开重建视图，确保显示的是 UserDefaults 里的最新设置
        let hosting = NSHostingController(rootView: SettingsView())
        // 先按 SwiftUI 内容定好尺寸再居中，否则用的是 0×0 的初始尺寸
        window.contentViewController = hosting
        let fitting = hosting.view.fittingSize
        window.setContentSize(fitting.height > 200 ? fitting : NSSize(width: 440, height: 620))
        // 不用 center()：它会刻意放在中心偏上的位置
        if let visible = NSScreen.main?.visibleFrame {
            let size = window.frame.size
            window.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2))
        }
        // 从输入法菜单打开时前台是别的 App，而输入法是 LSUIElement 后台进程：
        // 不切换激活策略的话窗口拿不到键盘焦点，文本域里的 ⌘A/⌘C/⌘V 全部失效
        NSApp.setActivationPolicy(.regular)
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }

    /// 关闭设置后回到后台输入法形态，不留 Dock 图标
    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.title = "字游设置"
        window.delegate = self
        // 标题栏透明，毛玻璃背景延伸到标题栏下面
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        // 后台应用激活时系统不会切换桌面空间，所以让窗口出现在当前空间（包括全屏应用之上）。
        // 不要设 hidesOnDeactivate：菜单关闭后焦点回到原 App，窗口会被立刻隐藏
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        return window
    }
}

/// 透出窗口后面内容的毛玻璃；SwiftUI 的 Material 只模糊窗口内部，做不到这一点
private struct WindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// 系统设置风格的行标题：彩色圆角方块里放白色 SF Symbol
private struct IconLabel: View {
    let title: String
    let symbol: String
    let color: Color

    init(_ title: String, symbol: String, color: Color) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(color, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

/// 键帽样式的按键
private struct KeyCaps: View {
    let keys: [String]

    init(_ keys: [String]) {
        self.keys = keys
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(.primary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15)))
            }
        }
    }
}

private struct SettingsView: View {
    private enum Connection {
        case unknown, checking, ok(String), failed(String)
    }

    @State private var schemeID = Preferences.schemeID
    @State private var buffersSentence = Preferences.buffersSentence
    @State private var candidateSizeID = Preferences.candidateSizeID
    @State private var foreignLanguage = Preferences.foreignLanguage
    @State private var endpoint = Preferences.translatorEndpoint
    @State private var model = Preferences.translatorModel
    @State private var models: [String] = []
    @State private var apiKey = Preferences.translatorAPIKey
    @State private var connection = Connection.unknown

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("输入方案").font(.headline)
                HStack {
                    IconLabel("中文输入", symbol: "keyboard", color: .blue)
                    Spacer()
                    Picker("", selection: $schemeID) {
                        ForEach(Preferences.schemes, id: \.id) { scheme in
                            Text(scheme.name).tag(scheme.id)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: schemeID) { id in Preferences.schemeID = id }
                }
                Picker(selection: $candidateSizeID) {
                    ForEach(Preferences.candidateSizes, id: \.id) { size in
                        Text(size.name).tag(size.id)
                    }
                } label: {
                    IconLabel("候选窗大小", symbol: "textformat.size", color: .orange)
                }
                .onChange(of: candidateSizeID) { id in Preferences.candidateSizeID = id }
                Toggle(isOn: $buffersSentence) {
                    IconLabel("整句翻译", symbol: "text.append", color: .purple)
                }
                .onChange(of: buffersSentence) { on in Preferences.buffersSentence = on }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("翻译").font(.headline)
                HStack {
                    IconLabel("外语", symbol: "globe", color: .green)
                    Spacer()
                    Picker("", selection: $foreignLanguage) {
                        ForEach(Preferences.foreignLanguages, id: \.self) { code in
                            Text(Preferences.languageName(code)).tag(code)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: foreignLanguage) { code in Preferences.foreignLanguage = code }
                }
                HStack {
                    IconLabel("翻译服务", symbol: "server.rack", color: .orange)
                    Spacer()
                    TextField("http://127.0.0.1:8080", text: $endpoint)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                        .onChange(of: endpoint) { value in Preferences.translatorEndpoint = value }
                    Button("检查") { Task { await checkConnection() } }
                }
                HStack {
                    IconLabel("模型", symbol: "cpu", color: .gray)
                    Spacer()
                    Picker("", selection: $model) {
                        Text("自动探测").tag("")
                        if !model.isEmpty, !models.contains(model) { Text(model).tag(model) }
                        ForEach(models, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 268)
                    .onChange(of: model) { value in Preferences.translatorModel = value }
                }
                HStack {
                    IconLabel("API Key", symbol: "key", color: .yellow)
                    Spacer()
                    SecureField("本地服务留空", text: $apiKey)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 268)
                        .onChange(of: apiKey) { value in Preferences.translatorAPIKey = value }
                }
                HStack(spacing: 6) {
                    Text(statusText)
                        .font(.caption)
                        .foregroundColor(connectionColor)
                    if case .checking = connection {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                }
                Text("支持任意 OpenAI 兼容接口：本地 llama.cpp（llama-server -m 模型.gguf --port 8080）、"
                     + "DeepSeek（https://api.deepseek.com，模型 deepseek-chat）等。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("快捷键").font(.headline)
                shortcutRow("切换方向", ["⇧ Shift"])
                shortcutRow("切换 ABC", ["⇪ Caps Lock"])
                shortcutRow("切换译文", ["↓", "Tab"])
                shortcutRow("切换高亮", ["←", "→"])
                shortcutRow("翻页", ["-", "="])
            }
        }
        .padding(20)
        .frame(width: 440)
        // 两轴都按内容撑开，否则窗口高度按 0 算，下面几行会被裁掉
        .fixedSize()
        .background(WindowBlur().ignoresSafeArea())
        .task { if shouldAutoCheck { await checkConnection() } }
    }

    private func shortcutRow(_ title: String, _ keys: [String]) -> some View {
        HStack {
            Text(title)
            Spacer()
            KeyCaps(keys)
        }
    }

    private var statusText: String {
        switch connection {
        case .unknown: return "尚未检查"
        case .checking: return "正在连接…"
        case let .ok(model): return "已连接 · \(model)"
        case let .failed(reason): return reason
        }
    }

    private var connectionColor: Color {
        switch connection {
        case .ok: return .green
        case .failed: return .red
        default: return .secondary
        }
    }

    private func checkConnection() async {
        connection = .checking
        do {
            models = (try? await LocalTranslator.shared.availableModels()) ?? []
            let detected = try await LocalTranslator.shared.probe()
            // 自动探测到的模型名回填到输入框，不然只有状态行能看到
            if model.isEmpty {
                model = detected
                Preferences.translatorModel = detected
            }
            connection = .ok(detected)
        } catch {
            log.error("翻译服务检查失败: \(error.localizedDescription, privacy: .public)")
            connection = .failed(error.localizedDescription)
        }
    }

    /// 没填 Key 又指向外部地址时不自动探测，避免一打开设置就报未连接
    private var shouldAutoCheck: Bool {
        if !apiKey.isEmpty { return true }
        return endpoint.contains("127.0.0.1") || endpoint.contains("localhost")
    }
}
