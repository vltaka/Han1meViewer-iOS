import AVFoundation
import Foundation
import KSPlayer

/// Read-only snapshots shared by the playback diagnostic breadcrumbs. Short
/// field names and values intentionally survive AppLogger's token redaction.
/// No URLs, media metadata, or account data belong in this trace.
@MainActor
enum KSPlayerPlaybackDiagnostics {
    static func objectID(_ object: AnyObject?) -> String {
        guard let object else { return "none" }
        return "0x" + String(UInt(bitPattern: ObjectIdentifier(object)), radix: 16)
    }

    static var uptime: String {
        String(format: "%.3f", ProcessInfo.processInfo.systemUptime)
    }

    static func clock(_ player: AVPlayer?, item: AVPlayerItem? = nil) -> String {
        let currentItem = item ?? player?.currentItem
        return "diag=v1 up=\(uptime) av=\(objectID(player)) item=\(objectID(currentItem)) " +
            "raw=\(player?.currentTime().seconds ?? .nan) itemt=\(currentItem?.currentTime().seconds ?? .nan) " +
            "rate=\(player?.rate ?? 0) tc=\(player?.timeControlStatus.rawValue ?? -1) " +
            "outs=\(currentItem?.outputs.count ?? 0)"
    }

    static func snapshot(_ engine: MediaPlayerProtocol?) -> String {
        guard let engine else { return "diag=v1 up=\(uptime) engine=none" }
        guard let av = engine as? KSAVPlayer else {
            return "diag=v1 up=\(uptime) engine=other wrap=\(engine.currentPlaybackTime)"
        }
        return "\(clock(av.player)) wrap=\(engine.currentPlaybackTime) " +
            "ps=\(av.playbackState) ls=\(av.loadState)"
    }
}
