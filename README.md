<p align="center">
  <img src="design/ziyou/png/app-icon-256.png" alt="字游" width="128">
</p>

<h1 align="center">字游 Zyo</h1>

<p align="center">
  边打字边翻译的 macOS 输入法 · 完全离线<br>
  <em>A macOS input method that translates as you type — fully offline, powered by Apple Translation.</em>
</p>

<p align="center">
  中文 · <a href="README.en.md">English</a><br>
  <a href="https://github.com/owenuone/Zyo/releases/latest">下载</a> ·
  <a href="#使用">使用</a>
</p>

打拼音时，候选窗第一行是候选词，第二行是**当前高亮候选的实时译文**。选候选就上屏中文，选译文就上屏外语。

<p align="center">
  <img src="docs/images/demo.gif" alt="边打字边翻译演示：打拼音出英文，单按 Shift 后打英文出中文" width="640">
</p>

<p align="center">
  <img src="docs/images/candidates-light.png" alt="选择候选词" width="440">
  <img src="docs/images/translation-dark.png" alt="选择译文" width="440">
</p>

## 特性

- **实时两行候选**：只翻译当前高亮的候选，切换高亮译文跟着变
- **翻译后端可自选**：默认调用本机 llama.cpp 的 OpenAI 兼容接口，也可填 DeepSeek 等任意兼容服务；译文流式返回，边生成边显示
- **全拼 / 双拼 / 五笔**：基于 [librime](https://github.com/rime/librime) 和 [雾凇拼音](https://github.com/iDvel/rime-ice)，支持全拼（自带简拼，如 `nh` → 你好）、小鹤 / 微软 / 自然码双拼，以及五笔 86、五笔 98、新世纪五笔（`z` 键拼音反查）
- **整句翻译**：选中的词先攒成整句，拼完一起翻译、一起上屏（可在设置中关闭）
- **双向翻译**：单按 Shift 在 中文 → 外语 和 外语 → 中文 之间切换
- **18 种外语**：英、德、法、西、意、葡、荷、波兰、土耳其、印尼、越南（双向）；日、韩、俄、乌克兰、阿拉伯、泰、印地（仅 中文 → 外语）
- **中英切换**：和系统输入法一样，短按 Caps Lock 在字游和 ABC 之间切换
- **词库自动更新**：每天在后台更新雾凇拼音词库
- 键盘和鼠标都能选，深色 / 浅色外观自动适配

## 安装

本机构建版需要 **macOS 12** 或更高版本，Intel 与 Apple Silicon 均可（当前构建为 x86_64）。

> 与原版差异：翻译改用 OpenAI 兼容接口（本地 llama.cpp 或 DeepSeek），候选窗毛玻璃改为图层圆角，所有 macOS 13/14/26 专有 API 已替换为 macOS 12 可用的写法。

1. 从 [Releases](https://github.com/owenuone/Zyo/releases/latest) 下载 `Zyo-<版本>.zip`，双击解压
2. 打开「**安装字游**」，点「立即安装」，输入管理员密码。字游会装到 `/Library/Input Methods`
   - 安装器没有经过 Apple 公证，第一次打开会提示「未打开"安装字游"」，点「完成」（不要点「移到废纸篓」）。然后到 **系统设置 → 隐私与安全性**，在「安全性」下方点「仍要打开」，弹窗里再点一次「仍要打开」，输入密码确认（之后点「立即安装」还会再要一次密码，属正常）

     <img src="docs/images/gatekeeper-open-anyway.png" alt="隐私与安全性中的「仍要打开」按钮" width="465">

3. **启用输入法**：安装过程中系统设置会弹出「允许"安装字游"启用"字游"？」，点「**允许**」，装完即可打字，无需注销
   - 如果点了「不允许」或跳过：注销重新登录一次，再到 系统设置 → 键盘 → 输入法 → 编辑 → `+` → 简体中文 → **字游**（英文系统下显示为 Zyo）手动添加
4. **配置翻译服务**：菜单栏输入法图标 → 设置…，填「翻译服务」「模型」「API Key」，点「检查」，状态显示「已连接 · 模型名」即成功
   - 本地 llama.cpp：`http://127.0.0.1:8080`，模型留空会自动探测
   - DeepSeek：`https://api.deepseek.com`，模型可选 `deepseek-chat` / `deepseek-flash`（后者更快）

安装时会编译词库，约 10 秒。卸载也用「安装字游」，点「直接卸载」。

> **请打开** 系统设置 → 键盘 → 输入法 → 编辑 里的「使用大写锁定键切换"ABC"输入法」，Caps Lock 中英切换由这个系统选项实现。长按 Caps Lock 是大写锁定，期间系统固定使用 ABC，再短按一次关掉大写锁定即可回到字游。

## 使用

| 按键 | 作用 |
|------|------|
| `1`–`6` / `Space` | 选择候选词（开启「整句翻译」时先进入整句，拼完后再按 `Space` 上屏） |
| `←` / `→` | 切换高亮候选，译文随之更新 |
| `+` | 未展开时展开 5 列候选网格；已展开时把光标下移一行，末行再按翻到下一批 |
| `1`–`5` | 展开网格时选中当前行对应编号 |
| `↑` `↓` | 展开网格时上下移动光标 |
| `-` | 上一页 |
| `↓` / `Tab` | 选中译文行，再按 `Space` / `Enter` 上屏译文 |
| `↑` | 从译文行回到候选行 |
| `Enter` | 上屏原始按键（拼音字母 / 英文），选中文不经过回车 |
| `Backspace` | 删除一个字母；拼音选完后删除整句的最后一个字 |
| `Esc` | 在候选行取消输入；展开网格时收起；在译文行回到候选行 |
| 单按 `Shift` | 切换翻译方向（中文 → 外语 ⇄ 外语 → 中文） |
| `Caps Lock` | 短按在字游和 ABC 之间切换（需打开系统选项，见上）；正在输入时先把原样字母上屏 |

鼠标点击候选词或译文行也可以直接上屏。

输入方案、整句翻译和外语在 **菜单栏输入法图标 → 设置…** 中选择。

## 已知限制

- 外语 → 中文 方向只能输入 ASCII 字母，带重音的字符（é、ü、ñ）和越南语声调无法输入
- 日、韩、俄等非拉丁字母语言的 外语 → 中文 方向按 英语 → 中文 处理
- 译文质量取决于所用模型；本地 4B 级小模型对长句可能不够准确
- 高亮候选变化就会请求一次翻译（有 150ms 防抖和缓存），走云端接口时注意调用量
- 密码输入框中 macOS 会禁用第三方输入法

## 隐私

翻译请求只发往你在设置里填写的翻译服务：填本机地址时不联网；填 DeepSeek 等云端服务时，当前高亮的候选文本会发送到该服务。API Key 保存在 Keychain，另有一份 `~/Library/Application Support/Zyo/api-key`（权限 0600）。除此之外只有每天从 GitHub 更新雾凇拼音词库，不发送输入内容。

## 从源码构建

```bash
make build       # 编译，产物在 build/Zyo.app
make install     # 安装到 /Library/Input Methods（需要管理员密码）
make restart     # 重新安装后重启输入法，并校验进程加载的是新二进制
make uninstall   # 卸载
make log         # 跟踪输入法日志
```

`make restart` 会先 `killall`、再切一次输入源触发系统用新二进制重启，最后比对运行进程与磁盘文件的 inode。重装后如果发现「改了代码却没生效」，通常是 IMKit 仍沿用旧进程，用这条命令即可。

## 反馈

使用问题和想法请到 [Discussions](https://github.com/owenuone/Zyo/discussions) 交流，遇到 bug 请提 [Issue](https://github.com/owenuone/Zyo/issues/new/choose)。

## 致谢

- [librime](https://github.com/rime/librime)：Rime 输入法引擎（BSD-3-Clause）
- [雾凇拼音 rime-ice](https://github.com/iDvel/rime-ice)：词库与输入方案（GPL-3.0）
- [极点五笔 86 rime-wubi86-jidian](https://github.com/KyleBing/rime-wubi86-jidian)：五笔 86 方案与词库（Apache-2.0）
- [rime-wubi98](https://github.com/lotem/rime-wubi98)：五笔 98 方案与词库（GPLv3）
- [wubi06_rime](https://github.com/byujiang/wubi06_rime)：新世纪五笔词库（GPL-3.0）
- [llama.cpp](https://github.com/ggml-org/llama.cpp) / DeepSeek：翻译后端

## 许可证

字游自己的代码采用 [MIT](LICENSE)。

**名称与品牌素材除外**：「字游」「Zyo」名称，以及 App 图标、菜单栏图标、吉祥物和表情（`design/`、`Resources/AppIcon.icns`、`Resources/icon.tiff`）保留所有权利，不在 MIT 授权范围内。介绍、评测或链接本项目时可以使用；原样转发官方发布的安装包也可以。fork 或衍生项目请换用其他名称和图标，以免用户误认为是字游官方版本。

安装包里附带的第三方组件各自保留原许可证：雾凇拼音、五笔 98、新世纪五笔的方案和词库为 GPL-3.0，极点五笔 86 为 Apache-2.0，librime 及其插件为 BSD-3-Clause。词库是 librime 运行时读取的数据文件，不与字游的代码链接。完整清单和版权声明见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。
