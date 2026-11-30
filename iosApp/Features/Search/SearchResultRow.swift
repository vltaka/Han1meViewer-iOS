import SwiftUI

struct SearchResultRow: View {
    let video: SearchVideoRow
    var coverLayout: VideoCoverLayout = .landscape
    var coverWidth: CGFloat = 96
    var coverHeight: CGFloat? = nil

    private var effectiveCoverWidth: CGFloat {
        coverWidth.isFinite && coverWidth > 0 ? coverWidth : 96
    }

    private var effectiveCoverHeight: CGFloat {
        if let coverHeight, coverHeight.isFinite, coverHeight > 0 {
            return coverHeight
        }
        return effectiveCoverWidth / coverLayout.aspectRatio
    }

    var body: some View {
        HStack(spacing: 12) {
            VideoCardCover(
                urlString: video.coverUrl,
                resizeWidth: min(1024, max(128, (effectiveCoverWidth / 64).rounded(.up) * 64)),
                layout: coverLayout,
                cornerRadius: 6
            )
            .frame(width: effectiveCoverWidth, height: effectiveCoverHeight)
            .clipped()

            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .lineLimit(2)
                if !video.metadata.isEmpty {
                    Text(video.metadata)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .videoCardSurface()
    }
}
