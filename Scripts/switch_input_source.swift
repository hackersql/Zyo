import Carbon
import Foundation

// 用法：swift Scripts/switch_input_source.swift <输入源 ID>
// 不带参数时打印当前输入源。重装后 IMKit 不会自动重启输入法进程，
// 需要切走再切回，系统才会用新二进制重新建立连接。

func identifier(_ source: TISInputSource) -> String? {
    guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID as CFString) else { return nil }
    let value = Unmanaged<CFTypeRef>.fromOpaque(raw).takeUnretainedValue()
    guard CFGetTypeID(value) == CFStringGetTypeID() else { return nil }
    return (value as! CFString) as String
}

let all = TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource] ?? []

if CommandLine.arguments.count > 1 {
    let target = CommandLine.arguments[1]
    guard let source = all.first(where: { identifier($0) == target }) else {
        print("未找到输入源 \(target)")
        exit(1)
    }
    print("select \(target): \(TISSelectInputSource(source))")
} else if let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() {
    print(identifier(current) ?? "-")
}
