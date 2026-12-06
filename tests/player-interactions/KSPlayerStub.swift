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
    public var currentPlaybackTime: TimeInterval = 0
    public var duration: TimeInterval = 100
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
    public private(set) var prepareCount = 0
    public private(set) var seeks: [SeekRequest] = []
    private struct DeferredSeek {
        let time: TimeInterval
        let autoPlay: Bool
        let result: Bool
        let completion: (Bool) -> Void
    }

    private var deferredSeeks: [DeferredSeek] = []
    public var defersSeekCompletions = false
    public var seekCompletionResult = true
    public private(set) var state: KSPlayerState = .initialized {
        willSet {
            if state != newValue { onState?(newValue) }
        }
    }

    public var pendingSeekCompletionCount: Int { deferredSeeks.count }

    public init() {}
    public func emit(_ state: KSPlayerState) { self.state = state }

    public func completeNextSeek(result: Bool? = nil) {
        guard !deferredSeeks.isEmpty else { return }
        let deferred = deferredSeeks.removeFirst()
        let finished = result ?? deferred.result
        if finished { player.currentPlaybackTime = deferred.time }
        if finished && deferred.autoPlay { play() }
        deferred.completion(finished)
    }

    public func prepareToPlay() {
        prepareCount += 1
        state = .preparing
    }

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
        if defersSeekCompletions {
            deferredSeeks.append(DeferredSeek(
                time: time, autoPlay: autoPlay, result: seekCompletionResult, completion: completion
            ))
            return
        }
        if seekCompletionResult { player.currentPlaybackTime = time }
        if seekCompletionResult && autoPlay { play() }
        completion(seekCompletionResult)
    }
}

public enum KSVideoPlayer {
    @MainActor
    public final class Coordinator {
        public var playerLayer: KSPlayerLayer?
        public init(layer: KSPlayerLayer? = nil) { playerLayer = layer }
    }
}
