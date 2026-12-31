import AppKit
import InputMethodKit

guard let connectionName = Bundle.main.infoDictionary?["InputMethodConnectionName"] as? String else {
    fatalError("Info.plist 缺少 InputMethodConnectionName")
}

if CommandLine.arguments.contains("--deploy") {
    let ok = RimeRuntime.shared.deployInForeground()
    exit(ok ? 0 : 1)
}

RimeRuntime.shared.start()
let server = IMKServer(name: connectionName, bundleIdentifier: Bundle.main.bundleIdentifier)
// 必须先初始化 NSApplication，NSApp 在此之前是 nil
let app = NSApplication.shared
app.mainMenu = makeMainMenu()
log.info("Zyo 已启动")
app.run()

/// AppKit 的 ⌘C/⌘V/⌘A 靠主菜单的 key equivalent 触发，没有「编辑」菜单时设置窗口里的输入框一律失效
private func makeMainMenu() -> NSMenu {
    let main = NSMenu()

    let editItem = NSMenuItem()
    let edit = NSMenu(title: "编辑")
    edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(.separator())
    edit.addItem(withTitle: "剪切", action: Selector(("cut:")), keyEquivalent: "x")
    edit.addItem(withTitle: "拷贝", action: Selector(("copy:")), keyEquivalent: "c")
    edit.addItem(withTitle: "粘贴", action: Selector(("paste:")), keyEquivalent: "v")
    edit.addItem(withTitle: "全选", action: Selector(("selectAll:")), keyEquivalent: "a")
    editItem.submenu = edit
    main.addItem(editItem)

    let windowItem = NSMenuItem()
    let windowMenu = NSMenu(title: "窗口")
    windowMenu.addItem(withTitle: "关闭", action: Selector(("performClose:")), keyEquivalent: "w")
    windowMenu.addItem(withTitle: "最小化", action: Selector(("performMiniaturize:")), keyEquivalent: "m")
    windowItem.submenu = windowMenu
    main.addItem(windowItem)

    return main
}
