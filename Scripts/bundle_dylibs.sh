#!/bin/bash
# 把 librime 官方发布版及其插件拷进 App 的 Contents/Frameworks，改为 @rpath 引用并重新签名。
# 官方版依赖已静态链接、最低 macOS 10.15，universal；本地构建按本机架构裁剪。
# 用法：Scripts/bundle_dylibs.sh <App 路径> <官方 librime 的 lib 目录> [架构]
set -euo pipefail

app="$1"
rime_lib="$2"
arch="${3:-$(uname -m)}"
exe="$app/Contents/MacOS/Zyo"
frameworks="$app/Contents/Frameworks"
plugins="$frameworks/rime-plugins"

mkdir -p "$plugins"
lipo "$rime_lib/librime.1.dylib" -thin "$arch" -output "$frameworks/librime.1.dylib"
for source in "$rime_lib"/rime-plugins/*.dylib; do
    plugin="$plugins/$(basename "$source")"
    lipo "$source" -thin "$arch" -output "$plugin"
    # 插件按 @rpath 引用 librime，自身没有 rpath
    install_name_tool -add_rpath "@loader_path/.." "$plugin" 2>/dev/null || true
done

# 开发版链接的是 vendor 里的 librime
old="$(otool -L "$exe" | awk '/librime/{print $1}')"
install_name_tool -change "$old" "@rpath/librime.1.dylib" "$exe" 2>/dev/null
install_name_tool -add_rpath "@executable_path/../Frameworks" "$exe" 2>/dev/null || true

# install_name_tool 会使原签名失效，先签各个 dylib 再签整个 App
find "$frameworks" -name '*.dylib' -exec codesign --force --sign - {} \;
codesign --force --sign - "$app"

files=("$exe" "$frameworks"/*.dylib "$plugins"/*.dylib)
# otool 输出里依赖行以空白开头，形如 "	@rpath/librime.1.dylib (...)"
if otool -L "${files[@]}" | awk '/^[[:space:]]/{print $1}' | grep -E 'librime' | grep -qv '^@rpath/'; then
    echo "仍有非 @rpath 的 librime 引用：" >&2
    otool -L "${files[@]}" | awk '/^[[:space:]]/{print $1}' | grep -E 'librime' | grep -v '^@rpath/' >&2
    exit 1
fi
echo "已打包 $(ls "$frameworks"/*.dylib "$plugins"/*.dylib | wc -l | tr -d ' ') 个 dylib（$arch）"
