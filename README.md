# Ben · macOS 划词工具

在 Safari、Chrome 或编辑器中选中文字，点一下鼠标旁的操作条，即可翻译或在本机转换简繁体。Ben 常驻菜单栏，翻译使用你自己配置的云端或本地模型。

<img src="docs/images/actions.png" width="166" alt="含汉字时的划词操作条，依次为翻译和简繁转换">

<p>
  <img src="docs/images/word.png" width="332" alt="双击英文单词后查看词义和词性">
  <img src="docs/images/translation.png" width="332" alt="翻译中文句子并展开原文对照">
</p>

**macOS 14+ · Swift 6 · AppKit 与 SwiftUI · [MITNC-1.1 源码可见许可](LICENSE)**

## 从源码运行

当前提供源码。默认构建目标是 Apple 芯片 Mac。请安装支持 Swift 6 的完整 Xcode 并完成首次启动，另需 [XcodeGen](https://github.com/yonaskolb/XcodeGen)、CMake 和 Python 3。

```bash
git clone https://github.com/leeeboo/Ben.git
cd Ben
brew install xcodegen cmake python
make run
```

首次构建时，[准备脚本](scripts/prepare-opencc.sh) 下载 OpenCC 1.4.2 官方源码包，校验 SHA-256，再编译静态库和词典。产物缓存在 `build/OpenCC`。应用包自带转换引擎和词典，运行时无需另装 OpenCC。

Ben 启动后会出现在菜单栏。若已有另一份 Ben 在运行，先从菜单栏退出旧版，再启动新构建。

## 选择划词功能

从菜单栏打开「管理划词功能」，或前往「偏好设置 → 划词功能」。默认启用两项，可分别开关。

| 功能 | 点击后的操作 |
| --- | --- |
| 翻译 | 将选中文字发送给你配置的模型，逐步显示译文 |
| 简 ⇄ 繁 | 在本机用 OpenCC 自动识别方向，简体转标准繁体，繁体转简体 |

操作条只显示当前选区可用的功能。选区含汉字时显示「简 ⇄ 繁」，中英混排也可以转换。只开简繁转换时，选中纯英文、数字或标点不会弹窗。全部关闭后 Ben 停止划词监听。也可以在设置侧栏底部或菜单栏临时暂停划词，保留各项选择。

在「划词功能」下方切换中文和英文示例，即可预览对应的操作条。预览只用示例文字，不会请求模型或改动剪贴板。

只用简繁转换时可以跳过模型配置。Ben 比较 OpenCC 的 `s2t` 和 `t2s` 结果，简繁混排时采用改动字数较多的方向，平局时转为繁体。转换保留空格和换行，不套用模型翻译的字数上限，点击「复制」即可取用结果，原文保持不变。

<img src="docs/images/conversion.png" width="332" alt="本地简转繁将理发师和发现中的发分别转换成髮和發">

<details>
<summary>查看功能开关和实时预览</summary>

<img src="docs/images/action-settings.png" width="820" alt="划词功能设置，每个功能都能单独开关，下方实时预览操作条">

</details>

## 首次使用

1. 在「系统设置 → 隐私与安全性 → 辅助功能」中允许 Ben 读取选区。重新编译后如果权限显示已开启但仍无法划词，请移除旧条目，再添加当前构建的 Ben.app。
2. 如需翻译，在引导页或「偏好设置 → 模型服务」选择服务商。云端服务填写自己的 API Key。本地可选择 Ollama 或 LM Studio，先启动对应服务并加载模型。
3. 输入模型名称，或点输入框右侧的箭头搜索。首次展开会请求模型列表，之后复用当前会话的缓存。列表底部可以手动刷新。服务不支持列出模型时，直接填写模型 ID 即可。
4. 点「测试连接」，再到浏览器中双击一个单词或拖选句子，点击「翻译」。默认译为简体中文，中文原文默认译为英语。

可用的服务预设包括 OpenAI、DeepSeek、OpenRouter、通义千问、SiliconFlow、Ollama 和 LM Studio。自定义服务需要兼容 OpenAI Chat Completions 流式接口。模型不支持可选参数时，请使用默认思考强度并关闭自定义温度。

## 阅读与操作

- **对照阅读**　展开原文，拖动卡片顶部调整位置。固定后，新的选区不会覆盖当前译文。按 Esc 或点关闭按钮退出。
- **切换语言**　在卡片顶部切换本次翻译的目标语言。要更改默认方向，进入「划词功能」，点「翻译」旁的「设置」，即可交换两种语言。这里也可以调整单次翻译上限和自定义提示词，提示词支持 `{{target_language}}` 占位符。
- **控制生成**　译文逐步显示。停止后可以复制已经生成的内容，也可以重试。
- **限制弹出范围**　从菜单栏暂停划词，或在「排除应用」添加不希望出现浮窗的应用。检测到 PopClip 时，Ben 会尝试将浮窗放在选区另一侧。

<details>
<summary>查看翻译和通用设置</summary>

<img src="docs/images/translation-settings.png" width="820" alt="翻译设置中的目标语言、单次翻译上限、模型服务入口和提示词">
<img src="docs/images/settings.png" width="820" alt="通用设置中的登录启动、辅助功能权限、剪贴板兼容模式和许可">

</details>

## 数据与权限

- **取词**　Ben 优先通过 macOS 辅助功能在本机读取选区。仅显示划词按钮时不会把选中文本发送给模型。
- **剪贴板**　兼容模式默认开启。无法直接读取时，Ben 可能模拟 ⌘C，并尝试恢复原剪贴板。检测到并发写入或切换应用时会放弃恢复。系统剪贴板无法保证所有并发写入都能被识别。可在「通用」关闭此功能。
- **本地转换**　简繁转换使用随包提供的词典，不会访问模型或发送选区。
- **联网**　翻译、重试和切换目标语言会将待译文本和提示词发给所选服务。获取模型列表会请求 `/models`，测试连接会发送示例文本 `Hello`。服务商可能按用量计费。处理敏感内容前请确认服务地址、传输方式和服务商的数据政策。
- **凭据**　API Key 按服务预设和接口地址分别保存在 macOS 钥匙串。其他偏好保存在本机用户设置中。请勿把密钥写进接口地址、提示词或问题报告。

## 开发与测试

工程定义在 [project.yml](project.yml)，生成的 Xcode 工程不纳入版本控制。修改目标、资源或构建参数时请更新工程定义。

| 命令 | 用途 |
| --- | --- |
| `make generate` | 生成 Ben.xcodeproj，可用 Xcode 打开 |
| `make test` | 运行 XCTest，使用测试配置，无需真实 API Key |
| `make build` | 构建 Debug 版 |
| `make release` | 构建本地临时签名的 Release 版 |

Release 产物位于 `build/DerivedData/Build/Products/Release/Ben.app`。构建脚本使用本地签名，未包含 Developer ID 签名或 Apple 公证步骤。

选区读取位于 [Selection](Ben/Core/Selection)，流式请求位于 [LLM](Ben/Core/LLM)，浮窗和设置位于 [UI](Ben/UI)。提交问题时，请提供 macOS 版本、发生问题的应用、复现步骤和经过脱敏的错误信息。

## 许可

Copyright © 2026 Albert

Ben 自有代码采用 [MIT + No Capture License 1.1](LICENSE)（`LicenseRef-MITNC-1.1`）。这是源码可见许可，包含针对特定主体和用途的限制，不属于 OSI 开源许可。使用、修改或再分发前请阅读完整条款。

[OpenCC 1.4.2](https://github.com/BYVoid/OpenCC/releases/tag/ver.1.4.2) 及本项目使用的词典遵循 [Apache-2.0](https://github.com/BYVoid/OpenCC/blob/ver.1.4.2/LICENSE)。Ben 使用上游原版源码、配置和词典构建流程。独立第三方组件保留各自的许可，不适用 Ben 的 MITNC-1.1 限制。再分发应用包时请保留 [第三方许可与署名](THIRD_PARTY_NOTICES.txt) 和 Ben 的许可文件。也可在「偏好设置 → 通用 → 关于 Ben → 第三方许可与署名」中查看。
