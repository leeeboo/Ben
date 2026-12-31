import AppKit
import SwiftUI

final class OnboardingWindow: NSWindow {}

struct OnboardingView: View {
    @Bindable var settings: AppSettings
    let onFinish: () -> Void
    let onPreviewOverlay: () -> Void

    @State private var currentStep = 0
    @State private var isTrusted = AccessibilityPermission.isTrusted
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            Group {
                switch currentStep {
                case 0:
                    permissionStep
                case 1:
                    apiSetupStep
                default:
                    readyStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)

            Divider()
            footer
        }
        .frame(width: 540, height: 480)
        .background(Palette.canvas(scheme))
        .tint(Palette.accent(scheme))
        .task {
            while !Task.isCancelled {
                isTrusted = AccessibilityPermission.isTrusted
                try? await Task.sleep(for: .milliseconds(900))
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BenAppIcon()

            VStack(alignment: .leading, spacing: 2) {
                Text("欢迎使用 Ben")
                    .font(.headline)
                Text("选中文字，点击浮窗即可翻译或转换简繁。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("步骤 \(currentStep + 1) / 3")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("第 1 步：授予「辅助功能」权限", systemImage: "hand.raised.circle.fill")
                .font(.title3.bold())

            Text("Ben 通过辅助功能读取你在其他应用中选中的文字，并在附近显示操作条。简繁转换在本机完成，点击「翻译」才会把选中文字发给模型。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Image(systemName: isTrusted ? "checkmark.circle.fill" : "clock.badge.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(isTrusted ? .green : .orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text(isTrusted ? "已成功获取辅助功能权限" : "等待授权中…")
                        .font(.subheadline.weight(.semibold))
                    Text(isTrusted ? "可继续配置翻译，或跳过配置使用本地简繁转换" : "点击下方按钮，在「系统设置 → 隐私与安全性 → 辅助功能」中打开 Ben")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(14)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))

            if !isTrusted {
                Button("打开系统设置并请求授权") {
                    AccessibilityPermission.requestPermissionPrompt()
                    AccessibilityPermission.openSystemSettings()
                }
                .buttonStyle(.borderedProminent)
            }

            Spacer()
        }
    }

    private var apiSetupStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("只用本地简繁转换可直接跳过，无需配置模型。").settingNote()
                ModelSettings(settings: settings, compact: true)
            }
        }
    }

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("准备就绪！", systemImage: "checkmark.seal.fill")
                .font(.title3.bold())
                .foregroundStyle(.green)

            Text("现在你可以在 Safari、Chrome、VS Code、备忘录、PDF 等任意应用中拖拽或双击选中文字，Ben 会显示已启用的划词功能。可在「划词功能」中分别开关。")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Text("示例文本（也可点击右侧按钮立即预览悬浮条）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text("图书馆每天早上九点开门。歡迎來到圖書館。")
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                Button("预览划词浮窗") {
                    onPreviewOverlay()
                }
                .disabled(settings.enabledActions.isEmpty)
                Spacer()
            }

            Spacer()
        }
    }

    private var footer: some View {
        HStack {
            if currentStep > 0 {
                Button("上一步") {
                    currentStep -= 1
                }
            }

            Spacer()

            if currentStep < 2 {
                Button("跳过") {
                    currentStep += 1
                }
                .buttonStyle(.borderless)

                Button("下一步") {
                    currentStep += 1
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("开始使用 Ben") {
                    settings.hasCompletedOnboarding = true
                    onFinish()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}
