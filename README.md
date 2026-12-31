# Ben · macOS 划词翻译

在 Safari、Chrome 或编辑器中选中文字，点一下鼠标旁的「翻译」，就能在原文旁边读译文。Ben 常驻菜单栏，使用你自己配置的云端或本地模型。

<p>
  <img src="docs/images/word.png" width="332" alt="双击英文单词后查看词义和词性">
  <img src="docs/images/translation.png" width="332" alt="翻译中文句子并展开原文对照">
</p>

**macOS 14+ · Swift 6 · AppKit 与 SwiftUI · [MITNC-1.1 源码可见许可](LICENSE)**

## 从源码运行

当前提供源码。默认构建目标是 Apple 芯片 Mac。请安装支持 Swift 6 的完整 Xcode 并完成首次启动，另需 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```bash
git clone https://github.com/leeeboo/Ben.git
cd Ben
brew install xcodegen
make run
```

Ben 启动后会出现在菜单栏。若已有另一份 Ben 在运行，先从菜单栏退出旧版，再启动新构建。

## 第一次翻译

1. 在「系统设置 → 隐私与安全性 → 辅助功能」中允许 Ben 读取选区。重新编译后如果权限显示已开启但仍无法划词，请移除旧条目，再添加当前构建的 Ben.app。
2. 在引导页或「偏好设置 → 模型服务」选择服务商。云端服务填写自己的 API Key。本地可选择 Ollama 或 LM Studio，先启动对应服务并加载模型。
3. 输入模型名称，或点输入框右侧的箭头搜索。首次展开会请求模型列表，之后复用当前会话的缓存。列表底部可以手动刷新。服务不支持列出模型时，直接填写模型 ID 即可。
4. 点「测试连接」，再到浏览器中双击一个单词或拖选句子，点击「翻译」。默认译为简体中文，中文原文默认译为英语。

可用的服务预设包括 OpenAI、DeepSeek、OpenRouter、通义千问、SiliconFlow、Ollama 和 LM Studio。自定义服务需要兼容 OpenAI Chat Completions 流式接口。模型不支持可选参数时，请使用默认思考强度并关闭自定义温度。

## 阅读与操作

- **对照阅读**　展开原文，拖动卡片顶部调整位置。固定后，新的选区不会覆盖当前译文。按 Esc 或点关闭按钮退出。
- **切换语言**　在卡片顶部切换本次翻译的目标语言。要更改默认方向，进入「翻译偏好」交换两种语言。自定义提示词支持 `{{target_language}}` 占位符。
- **控制生成**　译文逐步显示。停止后可以复制已经生成的内容，也可以重试。
- **限制弹出范围**　从菜单栏暂停划词，或在「排除应用」添加不希望出现浮窗的应用。检测到 PopClip 时，Ben 会尝试将浮窗放在选区另一侧。

<details>
<summary>查看通用设置</summary>

<img src="docs/images/settings.png" width="746" alt="划词开关、辅助功能权限、剪贴板兼容模式与单次翻译上限">

</details>

## 数据与权限

- **取词**　Ben 优先通过 macOS 辅助功能在本机读取选区。仅显示划词按钮时不会把选中文本发送给模型。
- **剪贴板**　兼容模式默认开启。无法直接读取时，Ben 可能模拟 ⌘C，并尝试恢复原剪贴板。检测到并发写入或切换应用时会放弃恢复。系统剪贴板无法保证所有并发写入都能被识别。可在「通用」关闭此功能。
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

本项目采用 [MIT + No Capture License 1.1](LICENSE)（`LicenseRef-MITNC-1.1`）。这是源码可见许可，包含针对特定主体和用途的限制，不属于 OSI 开源许可。使用、修改或再分发前请阅读完整条款。
