import SwiftUI

/// Compact Apple-style centered HUD for brief action feedback.
/// with a single big SF Symbol over a bold caption. Same design family
/// as the system volume / AirPods-connected indicators. Caller renders
/// it inside an `.overlay(alignment: .center)` and is responsible for
/// the appear/disappear animation; this view only describes the panel.
struct AppleStyleHUD: View {
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            iconView
                .font(.system(size: 34, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.primary)

            Text(message)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 8)
        }
        .frame(width: 176)
        .frame(minHeight: 108)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 18, x: 0, y: 5)
        .accessibilityElement(children: .combine)
    }

    /// Icon glyph. iOS 17+ gets the smooth replace contentTransition so
    /// updating the systemImage while the HUD is on screen cross-fades
    /// the glyph; pre-17 falls back to a plain swap.
    @ViewBuilder
    private var iconView: some View {
        if #available(iOS 17.0, *) {
            Image(systemName: systemImage)
                .contentTransition(.symbolEffect(.replace))
        } else {
            Image(systemName: systemImage)
        }
    }
}
