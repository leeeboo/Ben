import AppKit
import SwiftUI

struct OverlayRootView: View {
    let viewModel: OverlayViewModel
    var actions: [any SelectionAction]
    let onDrag: (Bool) -> Void

    var body: some View {
        switch viewModel.mode {
        case .hidden, .actionBar:
            ActionBarView(actions: actions, select: viewModel.executeAction)
        case .translation, .conversion:
            ResultCardView(viewModel: viewModel, onDrag: onDrag)
        }
    }
}

struct ActionBarView: View {
    let actions: [any SelectionAction]
    var select: ((any SelectionAction) -> Void)?

    var body: some View {
        Group {
            if actions.count <= 2 {
                row(showing: actions.count)
            } else {
                // Keep a single row. Prefer the longest prefix that fits with its overflow menu.
                ViewThatFits(in: .horizontal) {
                    ForEach((0...actions.count).reversed(), id: \.self) { count in
                        row(showing: count)
                    }
                }
            }
        }
        .allowsHitTesting(select != nil)
        .background(LinearGradient(colors: [Palette.ink, Color(red: 0.12, green: 0.17, blue: 0.21)],
                                   startPoint: .bottomTrailing, endPoint: .topLeading))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.8).allowsHitTesting(false))
    }

    private func row(showing count: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(actions.prefix(count), id: \.id) { action in
                if action.id != actions.first?.id {
                    Rectangle().fill(.white.opacity(0.18)).frame(width: 1, height: 15)
                }
                Button { select?(action) } label: {
                    HStack(spacing: 6) {
                        if action is ConvertChineseAction {
                            Text("简")
                            Image(systemName: action.systemImage)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Palette.mint)
                            Text("繁")
                        } else {
                            Image(systemName: action.systemImage)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Palette.mint)
                            Text(action.title)
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(OverlayButtonStyle(tint: .white, radius: 7))
                .accessibilityLabel(action.title)
                .help(action.title)
            }
            if count < actions.count {
                if count > 0 { Rectangle().fill(.white.opacity(0.18)).frame(width: 1, height: 15) }
                Menu {
                    ForEach(actions.dropFirst(count), id: \.id) { action in
                        Button(action.title) { select?(action) }
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Palette.mint).frame(width: 40, height: 34)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("更多功能")
            }
        }
        .fixedSize()
    }
}

private struct ResultCardView: View {
    let viewModel: OverlayViewModel
    let onDrag: (Bool) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    private var accent: Color { Palette.accent(scheme) }
    private var background: Color { Palette.surface(scheme) }
    private let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if viewModel.isSourceExpanded {
                source
            }
            result
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 14)
            Rectangle().fill(Color.primary.opacity(0.09)).frame(height: 1)
                .padding(.horizontal, 14)
            footer
        }
        .frame(width: viewModel.cardWidth)
        .background {
            ZStack {
                if !opaque { VisualEffectView(material: .popover, cornerRadius: 16) }
                background.opacity(opaque ? 1 : 0.91)
                LinearGradient(colors: [accent.opacity(0.055), .clear], startPoint: .topLeading, endPoint: .center)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(viewModel.isPinned ? accent.opacity(0.55) : Color.primary.opacity(0.14),
                                    lineWidth: viewModel.isPinned ? 1.3 : 0.8).allowsHitTesting(false))
    }

    private var header: some View {
        HStack(spacing: 5) {
            if case .conversion(let direction) = viewModel.mode {
                HStack(spacing: 7) {
                    if let direction {
                        Text(direction.source + "体中文")
                        Image(systemName: "arrow.right").font(.system(size: 10, weight: .medium))
                        Text(direction.target + "体中文").foregroundStyle(accent)
                    } else {
                        Text("简繁转换")
                    }
                    Text("本地").font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(accent.opacity(0.1), in: Capsule())
                        .foregroundStyle(accent)
                }
                .foregroundStyle(.secondary)
                .font(.system(size: 12, weight: .medium))
                .allowsHitTesting(false)
            } else {
                translationHeader
            }
            Spacer(minLength: 10)
            Button {
                viewModel.togglePin()
            } label: {
                Image(systemName: viewModel.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(viewModel.isPinned ? accent : Color.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(OverlayButtonStyle(tint: accent, fill: viewModel.isPinned ? 0.12 : 0))
            .help(viewModel.isPinned ? "取消固定" : "固定窗口")
            .accessibilityLabel(viewModel.isPinned ? "取消固定" : "固定窗口")
            Button {
                viewModel.close()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(OverlayButtonStyle())
            .help("关闭 (Esc)")
            .accessibilityLabel("关闭")
        }
        .padding(.leading, 16)
        .padding(.trailing, 9)
        .padding(.top, 9)
        .background { CardDragArea(onDrag: onDrag).frame(maxWidth: .infinity, maxHeight: .infinity) }
    }

    @ViewBuilder private var translationHeader: some View {
        HStack(spacing: 7) {
            Image(systemName: TranslateAction().systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
            Text(viewModel.detectedSourceLabel)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Image(systemName: "arrow.right")
                .font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(.secondary)
        .allowsHitTesting(false)

        Button {
            LanguageMenu.present(for: viewModel)
        } label: {
            HStack(spacing: 4) {
                Text(viewModel.targetLanguage.displayName)
                    .font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(accent)
            .padding(.horizontal, 8)
            .frame(height: 24)
        }
        .fixedSize()
        .buttonStyle(OverlayButtonStyle(tint: accent, fill: 0.1, radius: 9))
        .help("切换目标语言")
        .accessibilityLabel("目标语言，" + viewModel.targetLanguage.displayName)
    }

    private var source: some View {
        LimitedTextArea(maxHeight: 94) {
            Text(viewModel.sourceText)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .textSelection(.enabled)
        }
        .padding(.leading, 11)
        .overlay(alignment: .leading) {
            Capsule().fill(accent.opacity(0.48)).frame(width: 2.5)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    @ViewBuilder private var result: some View {
        let text = viewModel.translatedText
        if let error = viewModel.errorMessage {
            LimitedTextArea(maxHeight: 160) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(error).font(.system(size: 13)).lineSpacing(3).textSelection(.enabled)
                }
            }
        } else if text.isEmpty {
            HStack(spacing: 9) {
                if viewModel.isStreaming {
                    ProgressView().controlSize(.small).tint(accent)
                    Text(viewModel.isConversion ? "正在转换…" : viewModel.isReasoning ? "思考中…" : "正在翻译…")
                } else {
                    Image(systemName: "stop.circle")
                    Text(viewModel.isConversion ? "已停止转换" : "已停止翻译")
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
        } else {
            LimitedTextArea(maxHeight: 282) {
                Text(text)
                    .font(.system(size: viewModel.isShortSource ? 17 : 15, weight: viewModel.isShortSource ? .medium : .regular))
                    .foregroundStyle(.primary)
                    .lineSpacing(5)
                    .textSelection(.enabled)
            }
            .id(viewModel.requestNumber)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Button {
                viewModel.toggleSource()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(viewModel.isSourceExpanded ? 90 : 0))
                    Text(viewModel.isSourceExpanded ? "收起原文" : "原文")
                }
                .foregroundStyle(viewModel.isSourceExpanded ? accent : Color.secondary)
                .frame(height: 28)
                .padding(.horizontal, 7)
            }
            .buttonStyle(OverlayButtonStyle())
            if viewModel.wasTruncated {
                Text("已截断").font(.caption).foregroundStyle(.orange)
                    .help("仅翻译前 \(viewModel.sourceText.count) 个字符")
            }
            if viewModel.isConversion, viewModel.canCopy, viewModel.sourceText == viewModel.translatedText {
                Text("无需转换").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            if viewModel.isStreaming {
                Button {
                    viewModel.stopStreaming()
                } label: {
                    Label("停止", systemImage: "stop.fill")
                        .padding(.horizontal, 10).frame(height: 28)
                }
                .buttonStyle(OverlayButtonStyle(fill: 0.055))
            } else {
                if viewModel.stoppedWithPartialResult {
                    Text("已停止").font(.caption).foregroundStyle(.secondary)
                }
                if viewModel.errorMessage != nil && !viewModel.isConversion {
                    Button("打开设置") { viewModel.onOpenSettings?() }
                        .buttonStyle(.plain)
                        .foregroundStyle(accent)
                }
                if !viewModel.isConversion || !viewModel.canCopy {
                    Button {
                        viewModel.retryTranslation()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .medium))
                            if !viewModel.canCopy { Text("重试") }
                        }
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 28, minHeight: 28)
                        .padding(.horizontal, viewModel.canCopy ? 0 : 7)
                    }
                    .buttonStyle(OverlayButtonStyle())
                    .help(viewModel.isConversion ? "重新转换" : "重新翻译")
                    .accessibilityLabel(viewModel.isConversion ? "重新转换" : "重新翻译")
                }
                if viewModel.canCopy {
                    Button {
                        viewModel.copyTranslation()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: viewModel.showCopiedFeedback ? "checkmark" : "doc.on.doc")
                            Text(viewModel.showCopiedFeedback ? "已复制" : "复制")
                                .fontWeight(.semibold)
                        }
                        .frame(width: 74, height: 28)
                        .foregroundStyle(accent)
                    }
                    .buttonStyle(OverlayButtonStyle(tint: accent, fill: 0.12, radius: 9))
                    .help(viewModel.isConversion ? "复制转换结果" : "复制译文")
                }
            }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
    }
}

/// Measure the real SwiftUI text, including newlines and mixed scripts. A scroll
/// view is needed only when the unabridged text exceeds the available height.
private struct LimitedTextArea<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: () -> Content

    private var fullText: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            fullText
            ScrollView { fullText.padding(.trailing, 6) }
                .scrollIndicators(.visible)
                .scrollIndicatorsFlash(onAppear: true)
        }
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
    }
}
