import SwiftUI
import KSPlayer

@MainActor
private final class LocalVideoPlaybackProgress: ObservableObject {
    let videoCode: String
    let quality: String

    @Published private(set) var positionMillis: Int64
    private var pendingSeconds: TimeInterval?
    private var savePolicy = KSPlayerProgressSavePolicy()

    init(videoCode: String, quality: String) {
        self.videoCode = videoCode
        self.quality = quality
        let position = DownloadManager.shared.playbackPosition(videoCode: videoCode, quality: quality)
        positionMillis = position
        pendingSeconds = TimeInterval(position) / 1000
        savePolicy.reset(position: position)
    }

    func record(_ seconds: TimeInterval, force: Bool = false) {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int64.max) / 1000 else { return }
        pendingSeconds = seconds
        let millis = Int64(seconds * 1000)
        guard savePolicy.shouldSave(position: millis, now: ProcessInfo.processInfo.systemUptime, force: force) else { return }
        DownloadManager.shared.updatePlaybackPosition(videoCode: videoCode, quality: quality, positionMillis: millis)
        positionMillis = millis
    }

    func reset() {
        DownloadManager.shared.updatePlaybackPosition(videoCode: videoCode, quality: quality, positionMillis: 0)
        positionMillis = 0
        pendingSeconds = 0
        savePolicy.reset(position: 0)
    }

    func flush() {
        if let pendingSeconds { record(pendingSeconds, force: true) }
    }
}

/// Full-screen player for a locally-downloaded file. Reuses the project's
/// custom KSPlayerView (gestures, fullscreen auto-rotate, quality menu,
/// resume seek, floating back button) by feeding it a synthetic
/// VideoDetailScreenSnapshot whose single playback source is the local
/// file:// URL. Purely playback — no favorite / comments / related.
@MainActor
struct LocalVideoPlayerView: View {
    let videoCode: String
    let quality: String
    let title: String
    let fileURL: URL

    @State private var isFullscreen = false
    @State private var ownsFullscreenOrientation = false
    @State private var videoNaturalSize: CGSize?
    @StateObject private var playbackProgress: LocalVideoPlaybackProgress
    /// Mirrors the streaming detail page's preference so portrait videos
    /// can stay portrait in fullscreen.
    @AppStorage("force_portrait_fullscreen_for_vertical_videos")
    private var forcePortraitForVerticalVideos: Bool = true

    @Environment(\.dismiss) private var dismiss

    init(videoCode: String, quality: String, title: String, fileURL: URL) {
        self.videoCode = videoCode
        self.quality = quality
        self.title = title
        self.fileURL = fileURL
        _playbackProgress = StateObject(wrappedValue: LocalVideoPlaybackProgress(videoCode: videoCode, quality: quality))
    }

    private var snapshot: VideoDetailScreenSnapshot {
        VideoDetailScreenSnapshot.local(
            videoCode: videoCode,
            title: title,
            fileURL: fileURL,
            coverUrl: nil,
            playbackPositionMillis: playbackProgress.positionMillis
        )
    }

    var body: some View {
        KSPlayerView(
            snapshot: snapshot,
            isFullscreen: $isFullscreen,
            onProgress: { playbackProgress.record($0) },
            onPlaybackEnded: { playbackProgress.reset() },
            onBack: { dismiss() },
            onNaturalSize: { size in
                videoNaturalSize = size
                if isFullscreen {
                    AppOrientationController.shared.lockForFullscreen(to: fullscreenOrientation)
                    ownsFullscreenOrientation = true
                }
            },
            onFlushProgress: { playbackProgress.flush() }
        )
        .background(Color.black.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .hidesTabBarOnAppear()
        .logScreen("LocalPlayer v=\(videoCode)")
        .statusBarHidden(isFullscreen)
        .playerStatusBarAppearance(isFullscreen: isFullscreen)
        .onDisappear {
            playbackProgress.flush()
            if ownsFullscreenOrientation {
                AppOrientationController.shared.unlockAfterFullscreen()
                ownsFullscreenOrientation = false
            }
        }
        .task(id: isFullscreen) {
            let newValue = isFullscreen
            // Cancel the delayed rotation when the user toggles again or leaves.
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, isFullscreen == newValue else { return }
            if newValue {
                AppOrientationController.shared.lockForFullscreen(to: fullscreenOrientation)
                ownsFullscreenOrientation = true
            } else if ownsFullscreenOrientation {
                AppOrientationController.shared.unlockAfterFullscreen()
                ownsFullscreenOrientation = false
            }
        }
    }

    private var fullscreenOrientation: VideoFullscreenOrientation {
        let isPortraitVideo: Bool = {
            guard let size = videoNaturalSize else { return false }
            return size.height > size.width
        }()
        if isPortraitVideo && forcePortraitForVerticalVideos {
            return .portrait
        }
        return .landscape
    }
}
