import SwiftUI

/// Places intrinsically-sized chips in compact rows and wraps when the
/// available width is exhausted. Unlike an adaptive grid, chips do not stretch
/// to fill large empty cells.
struct TagChipFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let result = arrange(in: width, subviews: subviews)
        return CGSize(width: width.isFinite ? width : result.usedWidth, height: result.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(in: bounds.width, subviews: subviews)
        for (index, frame) in result.frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    private struct Arrangement {
        let frames: [CGRect]
        let height: CGFloat
        let usedWidth: CGFloat
    }

    private func arrange(in maxWidth: CGFloat, subviews: Subviews) -> Arrangement {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        let availableWidth = maxWidth.isFinite ? max(1, maxWidth) : CGFloat.infinity
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let measured = ideal.width > availableWidth
                ? subview.sizeThatFits(ProposedViewSize(width: availableWidth, height: nil))
                : ideal
            let size = CGSize(width: min(availableWidth, measured.width), height: measured.height)
            if x > 0, x + size.width > availableWidth {
                y += rowHeight + lineSpacing
                x = 0
                rowHeight = 0
            }
            frames.append(CGRect(x: x, y: y, width: size.width, height: size.height))
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }

        return Arrangement(frames: frames, height: y + rowHeight, usedWidth: usedWidth)
    }
}
