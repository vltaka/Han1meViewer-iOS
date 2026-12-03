// A small test double for the pinned KSPlayer public API. In particular, state
// callbacks run from willSet, just like KSPlayerLayer, to reproduce reentrancy.
import Foundation

public enum KSPlayerState: Equatable {
    case initialized, preparing, readyToPlay, buffering, bufferFinished
    case paused, playedToTheEnd, error

    public var isPlaying: Bool { self == .buffering || self == .bufferFinished }
}

@MainActor
public final class TestMediaPlayer {
    public var naturalSize = CGSize(width: 1920, height: 1080)
    public var isPlaying = false
    public init() {}
}

@MainActor
public final class KSPlayerLayer {
    public struct SeekRequest {
        public let time: TimeInterval
        public let autoPlay: Bool
    }

    public let player = TestMediaPlayer()
    public var onState: ((KSPlayerState) -> Void)?
    public var onSeek: (() -> Void)?
    public private(set) var playCount = 0
    public private(set) var pauseCount = 0
    public private(set) var seeks: [SeekRequest] = []
    public private(set) var state: KSPlayerState = .initialized {
        willSet {
            if state != newValue { onState?(newValue) }
        }
    }

    public init() {}
    public func emit(_ state: KSPlayerState) { self.state = state }

    public func play() {
        playCount += 1
        player.isPlaying = true
        state = .bufferFinished
    }

    public func pause() {
        pauseCount += 1
        player.isPlaying = false
        state = .paused
    }

    public func seek(time: TimeInterval, autoPlay: Bool, completion: @escaping (Bool) -> Void) {
        seeks.append(SeekRequest(time: time, autoPlay: autoPlay))
        onSeek?()
        if autoPlay { play() }
        completion(true)
    }
}

public enum KSVideoPlayer {
    @MainActor
    public final class Coordinator {
        public var playerLayer: KSPlayerLayer?
        public init(layer: KSPlayerLayer? = nil) { playerLayer = layer }
    }
}
