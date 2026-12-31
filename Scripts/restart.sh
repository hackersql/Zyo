#!/bin/bash
# 重装后重启输入法。
# 背景：替换 /Library/Input Methods 里的 App 后，IMKit 仍可能沿用旧进程（映射的是已被删除的旧二进制），
# 表现为「代码改了却没生效」。这个脚本负责装完再切一遍输入源，并校验进程加载的 inode 与磁盘一致。

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Zyo"
INSTALL_DIR="/Library/Input Methods"
BIN="$INSTALL_DIR/$APP_NAME.app/Contents/MacOS/$APP_NAME"
SWITCH="$ROOT/Scripts/switch_input_source.swift"

if [ "${SKIP_INSTALL:-0}" = "1" ]; then
    echo "1/4 跳过安装（SKIP_INSTALL=1，配合已手动拷贝的 App 使用）"
else
    echo "1/4 编译并安装"
    make -C "$ROOT" install || exit 1
fi

echo "2/4 结束残留进程"
killall "$APP_NAME" 2>/dev/null
sleep 1

echo "3/4 切换输入源触发重新启动"
swift "$SWITCH" com.apple.keylayout.ABC >/dev/null 2>&1
sleep 1
swift "$SWITCH" com.owen.inputmethod.Zyo >/dev/null 2>&1
sleep 2

if ! pgrep -f "MacOS/$APP_NAME" >/dev/null; then
    echo "    系统未自动拉起，手动启动"
    nohup "$BIN" >/dev/null 2>&1 &
    disown
    sleep 2
fi

echo "4/4 校验进程加载的是新二进制"
pid="$(pgrep -f "MacOS/$APP_NAME" | head -1)"
if [ -z "$pid" ]; then
    echo "    失败：进程没有启动"
    exit 1
fi
running="$(lsof -p "$pid" -a -d txt 2>/dev/null | grep -i "MacOS/$APP_NAME" | awk '{print $8}')"
on_disk="$(ls -i "$BIN" | awk '{print $1}')"
if [ "$running" = "$on_disk" ]; then
    echo "    OK  pid=$pid  inode=$running"
else
    echo "    警告：进程仍加载旧文件（运行 $running / 磁盘 $on_disk），请注销后重试"
    exit 1
fi
