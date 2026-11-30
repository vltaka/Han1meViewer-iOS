import SwiftUI

enum VideoCoverLayout: Equatable {
    case landscape
    case hanimePortrait

    var aspectRatio: CGFloat {
        switch self {
        case .landscape: 16.0 / 9.0
        case .hanimePortrait: 268.0 / 394.0
        }
    }
}

struct VideoCardCover<Overlay: View>: View {
    let urlString: String?
    let resizeWidth: CGFloat
    let layout: VideoCoverLayout
    let cornerRadius: CGFloat
    private let customAspectRatio: CGFloat?
    private let overlay: Overlay

    init(
        urlString: String?,
        resizeWidth: CGFloat,
        layout: VideoCoverLayout,
        cornerRadius: CGFloat = 10,
        aspectRatio: CGFloat? = nil,
        @ViewBuilder overlay: () -> Overlay
    ) {
        self.urlString = urlString
        self.resizeWidth = resizeWidth
        self.layout = layout
        self.cornerRadius = cornerRadius
        self.customAspectRatio = aspectRatio
        self.overlay = overlay()
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.gray.opacity(0.18)

                CachedRemoteImage(urlString: urlString, resizeWidth: resizeWidth)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
            }
        }
        .aspectRatio(customAspectRatio ?? layout.aspectRatio, contentMode: .fit)
        // Metadata must not enlarge short covers (for example 96pt at 4:1).
        .overlay { overlay }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension VideoCardCover where Overlay == EmptyView {
    init(
        urlString: String?,
        resizeWidth: CGFloat,
        layout: VideoCoverLayout,
        cornerRadius: CGFloat = 10
    ) {
        self.init(
            urlString: urlString,
            resizeWidth: resizeWidth,
            layout: layout,
            cornerRadius: cornerRadius,
            overlay: { EmptyView() }
        )
    }
}

private struct VideoCardSurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(8)
            .background(cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var cardBackground: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? .secondarySystemBackground
                : .systemBackground
        })
    }
}

extension View {
    func videoCardSurface() -> some View {
        modifier(VideoCardSurfaceModifier())
    }
}
