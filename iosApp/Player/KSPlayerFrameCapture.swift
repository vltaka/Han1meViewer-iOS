import AVFoundation
import KSPlayer
import Photos
import SwiftUI
import UIKit

struct KSPlayerCapturedFrame: Identifiable {
    let id = UUID()
    let image: UIImage
}

@MainActor
final class KSPlayerFrameCapture: ObservableObject {
    @Published var frame: KSPlayerCapturedFrame?
    @Published var errorMessage: String?
    @Published private(set) var isCapturing = false
    private var generation = UUID()
    private var imageGenerator: AVAssetImageGenerator?
    private var captureTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?

    func capture(player: MediaPlayerProtocol?) {
        guard !isCapturing else { return }
        guard let player, player.isReadyToPlay else {
            errorMessage = "视频尚未就绪，请稍后截图。"
            return
        }
        cancel()
        let request = generation
        isCapturing = true
        captureTask = Task { @MainActor [weak self] in
            // Decode a media frame; never snapshot controls or the screen.
            let image: CGImage?
            if let av = player as? KSAVPlayer, let item = av.player.currentItem, let self {
                let generator = AVAssetImageGenerator(asset: item.asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 3840, height: 3840)
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                self.imageGenerator = generator
                let time = item.currentTime()
                image = await withCheckedContinuation { continuation in
                    generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, cgImage, _, _, _ in
                        continuation.resume(returning: cgImage)
                    }
                }
            } else {
                image = await player.thumbnailImageAtCurrentTime()
            }
            guard !Task.isCancelled, let self, self.generation == request else { return }
            self.timeoutTask?.cancel()
            self.timeoutTask = nil
            self.captureTask = nil
            self.imageGenerator = nil
            self.isCapturing = false
            if let image {
                self.frame = KSPlayerCapturedFrame(image: UIImage(cgImage: image))
            } else {
                self.errorMessage = "未能取得当前视频画面，请稍后重试。"
            }
        }
        timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, let self, self.generation == request else { return }
            self.cancel()
            self.errorMessage = "截取画面超时，请稍后重试。"
        }
    }

    func cancel() {
        generation = UUID()
        imageGenerator?.cancelAllCGImageGeneration()
        imageGenerator = nil
        captureTask?.cancel()
        timeoutTask?.cancel()
        captureTask = nil
        timeoutTask = nil
        isCapturing = false
    }
}

struct KSPlayerFramePreview: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var sharesImage = false
    @State private var isSaving = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("截取的视频画面")
                if let message { Text(message).font(.footnote).multilineTextAlignment(.center) }
                HStack(spacing: 24) {
                    Button(action: saveImage) { Label(isSaving ? "正在保存…" : "保存到相册", systemImage: "square.and.arrow.down") }
                        .disabled(isSaving)
                    Button { sharesImage = true } label: { Label("分享", systemImage: "square.and.arrow.up") }
                }
                .buttonStyle(.bordered)
            }
            .padding()
            .navigationTitle("视频截图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .sheet(isPresented: $sharesImage) { KSPlayerImageShareSheet(image: image) }
    }

    private func saveImage() {
        guard !isSaving else { return }
        isSaving = true
        Task { @MainActor in
            let authorization = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard authorization == .authorized || authorization == .limited else {
                message = "未获得保存权限，可在系统设置中允许添加照片，或使用分享。"
                isSaving = false
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
                message = "已保存到相册。"
            } catch {
                message = "保存失败，请稍后重试。"
            }
            isSaving = false
        }
    }
}

private struct KSPlayerImageShareSheet: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = controller.view
        controller.popoverPresentationController?.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.midY, width: 1, height: 1)
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
