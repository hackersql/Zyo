// swift-tools-version: 5.7
import PackageDescription

let package = Package(
    name: "Zyo",
    platforms: [.macOS(.v12)],
    targets: [
        .target(name: "ZyoCore"),
        // vendor/librime-macos（官方 universal 预编译版），通过 pkg-config 找头文件和库
        .systemLibrary(name: "CRime", pkgConfig: "rime", providers: [.brew(["librime"])]),
        .executableTarget(
            name: "Zyo",
            dependencies: ["ZyoCore", "CRime"]
        ),
    ]
)
