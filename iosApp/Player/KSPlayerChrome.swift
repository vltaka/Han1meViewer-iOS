import SwiftUI

struct KSPlayerGlassPanel: ViewModifier {
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .ksPlayerLiquidGlass(in: shape)
            .shadow(color: .black.opacity(0.10), radius: 8, x: 0, y: 3)
    }
}

extension View {
    func ksPlayerGlassPanel(cornerRadius: CGFloat = 16) -> some View {
        modifier(KSPlayerGlassPanel(cornerRadius: cornerRadius))
    }

    @ViewBuilder
    func ksPlayerLiquidGlass<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.clear, in: shape)
        } else {
            // Keep older systems transparent too; material adds a visible gray fill.
            overlay {
                shape.stroke(.white.opacity(0.18), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct KSPlayerGlassButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.88 : 1)
            .scaleEffect(reduceMotion || !configuration.isPressed ? 1 : 0.96)
            .animation(
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72),
                value: configuration.isPressed
            )
    }
}

struct KSPlayerLoadingHUD: View {
    let phase: KSPlayerPresentationPhase
    let speedText: String?

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(.white)
                .scaleEffect(1.25)
            Text(label)
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .ksPlayerGlassPanel(cornerRadius: 18)
        .allowsHitTesting(false)
    }

    private var label: String {
        let loading: String
        switch phase {
        case .preparing: loading = String(localized: "正在准备播放…")
        case .buffering: loading = String(localized: "正在缓冲…")
        case .ready, .failed: loading = String(localized: "加载中")
        }
        guard let speedText else { return loading }
        return "\(loading) · \(speedText)"
    }
}

struct KSPlayerErrorHUD: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.title2)
            Text("播放失败").font(.headline)
            Text(message)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(3)
                .multilineTextAlignment(.center)
            Button(action: onRetry) {
                Text("重试")
                    .font(.headline)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(KSPlayerGlassButtonStyle())
        }
        .foregroundStyle(.white)
        .frame(maxWidth: 280)
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .ksPlayerGlassPanel(cornerRadius: 18)
    }
}

struct KSPlayerQualityNotice: View {
    let quality: String

    var body: some View {
        Label(String(format: String(localized: "网络不稳定，已切换至%@"), quality), systemImage: "arrow.down.right.and.arrow.up.left")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .ksPlayerGlassPanel(cornerRadius: 16)
            .allowsHitTesting(false)
    }
}

struct KSPlayerValueHUD: View {
    let systemImage: String
    let label: String
    let value: Float

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .frame(width: 22)
            Text(label).font(.subheadline.weight(.semibold))
            ProgressView(value: Double(value), total: 1)
                .progressViewStyle(.linear)
                .tint(.white)
                .frame(width: 92)
            Text("\(Int((value * 100).rounded()))%")
                .font(.caption.monospacedDigit().weight(.semibold))
                .frame(width: 38, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .ksPlayerGlassPanel(cornerRadius: 18)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) \(Int((value * 100).rounded()))%")
    }
}

struct KSPlayerSeekHUD: View {
    let delta: TimeInterval
    let target: TimeInterval
    let total: TimeInterval

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: delta >= 0 ? "goforward" : "gobackward")
                .font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(delta >= 0 ? "+" : "−")\(KSPlayerDisplayFormatter.time(abs(delta)))")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                Text("\(KSPlayerDisplayFormatter.time(target)) / \(KSPlayerDisplayFormatter.time(total))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .ksPlayerGlassPanel(cornerRadius: 18)
        .accessibilityElement(children: .combine)
    }
}

struct KSPlayerBoostHint: View {
    let rate: Float

    var body: some View {
        Label("长按加速 · \(KSPlayerDisplayFormatter.rate(rate))", systemImage: "forward.fill")
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .ksPlayerGlassPanel(cornerRadius: 18)
            .allowsHitTesting(false)
    }
}

struct KSPlayerIconButton: View {
    let systemImage: String
    let label: String
    var scale: CGFloat = 1
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14 * scale, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34 * scale, height: 34 * scale)
                .frame(width: max(44, 44 * scale), height: max(44, 44 * scale))
                .contentShape(Rectangle())
                .shadow(color: .black.opacity(0.7), radius: 2, x: 0, y: 1)
        }
        .buttonStyle(KSPlayerGlassButtonStyle())
        .accessibilityLabel(label)
        .accessibilityHint("双击执行")
    }
}

struct KSPlayerEmptyPlaceholder: View {
    var body: some View {
        ZStack {
            Color.black
            VStack(spacing: 10) {
                Image(systemName: "play.slash")
                    .font(.title)
                    .foregroundStyle(.white)
                Text("未解析到可播放源")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
            }
        }
    }
}
