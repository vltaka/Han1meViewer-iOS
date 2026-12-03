import SwiftUI

/// Keeps the competing tap, pinch, long-press, and swipe recognizers in one
/// place. Gesture state and player commands stay owned by `KSPlayerView`;
/// this modifier arbitrates tap-vs-drag so any deliberate movement cancels tap.
struct KSPlayerGestureModifier: ViewModifier {
    let onDoubleTap: (CGPoint) -> Void
    let onSingleTap: () -> Void
    let onPinchChanged: () -> Void
    let onPinchEnded: (CGFloat) -> Void
    let onDragChanged: (DragGesture.Value) -> Void
    let onDragEnded: () -> Void

    @State private var isTrackingTouch = false
    @State private var movementExceededTapSlop = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(count: 2)
                    .exclusively(before: SpatialTapGesture())
                    .onEnded { gesture in
                        switch gesture {
                        case let .first(doubleTap):
                            guard consumeTapEligibility() else { return }
                            onDoubleTap(doubleTap.location)
                        case .second:
                            guard consumeTapEligibility() else { return }
                            onSingleTap()
                        }
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { _ in
                        movementExceededTapSlop = true
                        onPinchChanged()
                    }
                    .onEnded { value in
                        onPinchEnded(value)
                        isTrackingTouch = false
                        movementExceededTapSlop = false
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isTrackingTouch {
                            isTrackingTouch = true
                            movementExceededTapSlop = false
                        }
                        if hypot(value.translation.width, value.translation.height) > 8 {
                            movementExceededTapSlop = true
                        }
                        onDragChanged(value)
                    }
                    .onEnded { _ in
                        onDragEnded()
                        isTrackingTouch = false
                    }
            )
    }

    /// Keep the movement result through DragGesture.onEnded so the tap
    /// recognizer can consume it, then clear it for the next interaction.
    private func consumeTapEligibility() -> Bool {
        let isEligible = !movementExceededTapSlop
        movementExceededTapSlop = false
        return isEligible
    }
}
