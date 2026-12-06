import AVFoundation
import SwiftUI
import UIKit

/// Centralizes mount/unmount cleanup and observer-driven side effects so the
/// player surface remains focused on rendering and KSPlayer callbacks.
struct KSPlayerLifecycleModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var volumeObserver: SystemVolumeObserver
    let isWaitingForPlayback: Bool
    let isPlaying: Bool
    let onAppear: () -> Void
    let onDisappear: () -> Void
    let onWaitingChanged: (Bool) -> Void
    let onPhysicalVolumeChanged: () -> Void
    let onAudioRouteChanged: () -> Void
    let onScenePhaseChanged: (ScenePhase) -> Void
    let onDiagnostics: (String) -> Void

    func body(content: Content) -> some View {
        content
            .onAppear {
                logLifecycle("appear")
                onAppear()
            }
            .onDisappear {
                logLifecycle("disappear")
                onDisappear()
            }
            .onValueChange(of: isWaitingForPlayback, perform: onWaitingChanged)
            .onValueChange(of: scenePhase) { phase in
                logLifecycle("scene-phase")
                onScenePhaseChanged(phase)
            }
            .onValueChange(of: volumeObserver.changeTick) { _ in
                onPhysicalVolumeChanged()
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
                onAudioRouteChanged()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
                logLifecycle("capture")
            }
    }

    private var isScreenCaptured: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .contains { $0.screen.isCaptured }
    }

    private func logLifecycle(_ event: String) {
        guard AppLogger.isEnabled else { return }
        AppLogger.log(
            "player lifecycle event=\(event) scene=\(scenePhase) captured=\(isScreenCaptured) " +
                "playing=\(isPlaying) waiting=\(isWaitingForPlayback)"
        )
        onDiagnostics(event)
    }
}
