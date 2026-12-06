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

enum KSPlayerTransportPosition: String, CaseIterable, Identifiable {
    case center
    case bottom

    var id: String { rawValue }
    var title: String {
        switch self {
        case .center: return "居中"
        case .bottom: return "画面内底部"
        }
    }
}

enum KSPlayerDoubleTapZones {
    static let centerWidthRange: ClosedRange<Double> = 0.2...0.8
    static let defaultCenterWidth = 1.0 / 3.0

    static func isInCenter(x: Double, width: Double, centerWidth: Double) -> Bool {
        guard x.isFinite, width.isFinite, width > 0 else { return false }
        let ratio = min(max(centerWidth.isFinite ? centerWidth : defaultCenterWidth,
                            centerWidthRange.lowerBound), centerWidthRange.upperBound)
        let sideRatio = (1 - ratio) / 2
        return x >= width * sideRatio && x < width * (1 - sideRatio)
    }

    static func isOnLeft(x: Double, width: Double, centerWidth: Double) -> Bool {
        guard x.isFinite, width.isFinite, width > 0 else { return false }
        let ratio = min(max(centerWidth.isFinite ? centerWidth : defaultCenterWidth,
                            centerWidthRange.lowerBound), centerWidthRange.upperBound)
        return x < width * ((1 - ratio) / 2)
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

struct KSPlayerControlLayout {
    let componentScale: Double
    let transportScale: Double
    let componentScaleRange: ClosedRange<Double>
}

/// Geometry only, never playback state. Settings use the most recent player
/// viewport so their upper bound matches the surface the user was adjusting.
struct KSPlayerControlViewport: Codable, Equatable {
    let width: Double
    let height: Double
    let isFullscreen: Bool
    let hasQuality: Bool
    let hasEpisodes: Bool

    var encoded: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(self) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func decode(_ value: String) -> Self? {
        guard let data = value.data(using: .utf8),
              let viewport = try? JSONDecoder().decode(Self.self, from: data),
              viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 0, viewport.height > 0 else { return nil }
        return viewport
    }

    func layout(
        component: Double,
        transport: Double,
        showsSkipButtons: Bool,
        lockPosition: KSPlayerLockPosition,
        transportPosition: KSPlayerTransportPosition = .center
    ) -> KSPlayerControlLayout {
        let compact = width < 520
        func chromeHeight(_ scale: Double) -> Double {
            let target = max(44, 44 * scale)
            let titleHeight = compact && !isFullscreen ? 20.0 : 0
            let fullscreenStatusHeight = isFullscreen ? 22.0 : 0
            let header = target + titleHeight + fullscreenStatusHeight
            return header + target + (isFullscreen ? 35 : 33) * scale
        }
        func centerWidth(_ scale: Double) -> Double {
            showsSkipButtons
                ? max(44, 56 * scale) + 2 * max(44, 44 * scale) + 2 * (isFullscreen ? 20 : 12) * scale
                : max(44, 56 * scale)
        }
        func lockReserve(_ scale: Double) -> Double {
            lockPosition == .bottomLeft ? 0 : 2 * (max(44, 44 * scale) + 8)
        }
        func transportFits(_ scale: Double) -> Bool {
            centerWidth(scale) + lockReserve(0.75) <= width
                && chromeHeight(0.75) + max(44, 56 * scale) + 12 <= height
        }
        let transportLimit = KSPlayerControlSizing.maximumScale(upTo: 3, fits: transportFits)
        let fittedTransport = min(
            KSPlayerControlSizing.normalized(transport, range: KSPlayerControlSizing.transportScaleRange),
            transportLimit
        )
        func componentsFit(_ scale: Double) -> Bool {
            let target = max(44, 44 * scale)
            let needsBottomTransport = transportPosition == .bottom
            let useCompactOptions = needsBottomTransport && width < 560
            let menuCount = useCompactOptions ? 1.0 : (1.0 + (hasQuality ? 1.0 : 0.0))
            let menus = menuCount * 72.0 * scale
            let iconCount = needsBottomTransport
                ? (useCompactOptions ? 0.0 : (1.0 + (hasEpisodes ? 1.0 : 0.0)))
                : (hasEpisodes ? 2.0 : 1.0)
            let icons = iconCount * target
            let actionCount = menuCount + iconCount
            let spacing = (needsBottomTransport ? 6.0 : 10.0) * scale
            let actionGaps = max(0, actionCount - 1) * spacing
            let lockWidth = lockPosition == .bottomLeft ? target : 0
            let spacerWidth = (needsBottomTransport ? 8.0 : 0.0) * scale + 2 * spacing
            let rightActionWidth = menus + icons + actionGaps
            let rowWidth = lockWidth + spacerWidth + rightActionWidth
            let headerWidth = max(4 * target + 32, compact ? 0 : (isFullscreen ? 480 : 388) * scale)
            let centerFits = needsBottomTransport
                ? centerWidth(scale) + 2 * (max(rightActionWidth, lockWidth) + 8 * scale) <= width
                : centerWidth(fittedTransport) + lockReserve(scale) <= width
            let centerHeight = needsBottomTransport
                ? max(0, max(44, 56 * scale) - target)
                : max(44, 56 * fittedTransport)
            return max(rowWidth, headerWidth) <= width
                && centerFits
                && chromeHeight(scale) + centerHeight + 12 <= height
        }
        let maximum = KSPlayerControlSizing.maximumScale(upTo: max(0.75, width / 44), fits: componentsFit)
        let upperBound = max(0.75, floor((maximum + 0.00000001) * 20) / 20)
        let range = 0.75...upperBound
        let componentScale = KSPlayerControlSizing.normalized(component, range: range)
        return KSPlayerControlLayout(
            componentScale: componentScale,
            transportScale: transportPosition == .bottom ? componentScale : fittedTransport,
            componentScaleRange: range
        )
    }
}

enum KSPlayerControlSizing {
    static let transportScaleRange: ClosedRange<Double> = 0.75...3
    static let storedComponentScaleRange: ClosedRange<Double> = 0.75...Double.greatestFiniteMagnitude

    static func normalized(_ value: Double, range: ClosedRange<Double>, fallback: Double = 1) -> Double {
        let candidate = value.isFinite ? value : (fallback.isFinite ? fallback : 1)
        return min(max(candidate, range.lowerBound), range.upperBound)
    }

    static func maximumScale(upTo upper: Double, fits: (Double) -> Bool) -> Double {
        var lower = 0.75
        var upper = max(lower, upper.isFinite ? upper : lower)
        if fits(upper) { return upper }
        for _ in 0..<40 {
            let middle = (lower + upper) / 2
            if fits(middle) { lower = middle } else { upper = middle }
        }
        return lower
    }

    static func episodeCoverScaleRange(width: Double, height: Double, controlScale: Double) -> ClosedRange<Double> {
        let scale = normalized(controlScale, range: storedComponentScaleRange)
        let textReserve = max(72, 72 * scale)
        let maxWidth = max(80, width - 24 - 16 * scale - 10 - textReserve)
        let maxHeight = max(48, height - max(44, 44 * scale) - 12 * scale - 24 - 16 * scale)
        let maximum = min(maxWidth / 100, maxHeight / 60)
        return 0.8...max(0.85, floor(maximum * 20) / 20)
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
