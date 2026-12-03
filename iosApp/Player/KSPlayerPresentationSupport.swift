import Foundation

/// Stored values are shared by playback settings and both lock/unlock surfaces.
enum KSPlayerLockPosition: String, CaseIterable, Identifiable {
    case bottomLeft = "bottom-left"
    case centerLeft = "center-left"
    case centerRight = "center-right"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .bottomLeft: return "左下角"
        case .centerLeft: return "左侧居中"
        case .centerRight: return "右侧居中"
        }
    }
}

enum KSPlayerDisplayMode: String, CaseIterable, Identifiable {
    case fit, fill, stretch
    case ratio16x9, ratio4x3, ratio18x9, ratio185x1, ratio235x1

    var id: String { rawValue }
    var title: String {
        switch self {
        case .fit: return "适应屏幕"
        case .fill: return "裁剪铺满"
        case .stretch: return "拉伸铺满"
        case .ratio16x9: return "16:9"
        case .ratio4x3: return "4:3"
        case .ratio18x9: return "18:9"
        case .ratio185x1: return "1.85:1"
        case .ratio235x1: return "2.35:1"
        }
    }
    var forcedRatio: Double? {
        switch self {
        case .ratio16x9: return 16.0 / 9.0
        case .ratio4x3: return 4.0 / 3.0
        case .ratio18x9: return 2
        case .ratio185x1: return 1.85
        case .ratio235x1: return 2.35
        default: return nil
        }
    }
    /// Fixed ratios fit within the viewport; the renderer stretches only inside
    /// this frame. fit/fill/stretch retain the full viewport for videoGravity.
    func frame(width: Double, height: Double) -> (width: Double, height: Double) {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return (0, 0) }
        guard let ratio = forcedRatio else { return (width, height) }
        if width / height > ratio { return (height * ratio, height) }
        return (width, width / ratio)
    }
}

/// Bound steady-play writes by elapsed time, not video time (which can jump).
/// Pause/background/exit force the latest value through without duplicates.
struct KSPlayerProgressSavePolicy {
    private(set) var lastPosition: Int64?
    private var lastSavedAt: TimeInterval?
    let interval: TimeInterval = 5

    mutating func reset(position: Int64? = nil) {
        lastPosition = position
        lastSavedAt = nil
    }

    mutating func shouldSave(position: Int64, now: TimeInterval, force: Bool = false) -> Bool {
        guard position >= 0, now.isFinite, position != lastPosition else { return false }
        if !force, let lastSavedAt, now >= lastSavedAt, now - lastSavedAt < interval { return false }
        lastPosition = position
        lastSavedAt = now
        return true
    }
}

enum KSPlayerControlSizing {
    static let componentScaleRange: ClosedRange<Double> = 0.75...1.5
    static let transportScaleRange: ClosedRange<Double> = 0.75...1.5
    static let episodeCoverScaleRange: ClosedRange<Double> = 0.8...1.6

    static func normalized(_ value: Double, range: ClosedRange<Double>, fallback: Double = 1) -> Double {
        guard value.isFinite else { return min(max(fallback, range.lowerBound), range.upperBound) }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Detect missing output timestamps, never static pixels. A stationary scene
/// still delivers frames. This is a diagnostic heuristic, not proof that the
/// AVPlayerLayer stopped displaying, and never seeks or reloads automatically.
struct KSPlayerVideoHealthPolicy {
    private var previousTime: TimeInterval?
    private var lastFrameAt: TimeInterval?
    private var graceUntil: TimeInterval = 0
    private var reported = false

    mutating func reset(now: TimeInterval) {
        previousTime = nil
        lastFrameAt = nil
        graceUntil = now + 6
        reported = false
    }

    mutating func sample(now: TimeInterval, playbackTime: TimeInterval, hasNewFrame: Bool, monitoring: Bool) -> Bool {
        guard now.isFinite, playbackTime.isFinite, monitoring else {
            reset(now: now.isFinite ? now : 0)
            return false
        }
        defer { previousTime = playbackTime }
        guard let previousTime else {
            lastFrameAt = now
            graceUntil = now + 6
            return false
        }
        let delta = playbackTime - previousTime
        guard delta > 0.01, delta < 8 else {
            reset(now: now)
            return false
        }
        if hasNewFrame {
            lastFrameAt = now
            reported = false
            return false
        }
        guard now >= graceUntil, let lastFrameAt, now - lastFrameAt >= 8, !reported else { return false }
        reported = true
        return true
    }
}
