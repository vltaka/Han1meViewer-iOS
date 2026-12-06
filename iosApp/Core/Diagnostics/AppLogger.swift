import Foundation
import SwiftUI

/// Lightweight on-device diagnostic logger. Records a breadcrumb trail of
/// the user's navigation / key actions to a plain-text file in the app's
/// Documents/Logs directory, which is exposed in the Files app (via
/// UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace) so users can
/// grab it and attach it to a GitHub issue.
///
/// Privacy:
/// - Disabled-able from Settings (diagnostic_logging_enabled).
/// - Only call sites we control feed it, and every line passes through a
///   redactor that masks anything that looks like an email, a cookie /
///   token (long hex/base64 runs), or an Authorization/Cookie header
///   value, so secrets and PII don't leak into the file.
/// - Everything stays on the device; it's never uploaded automatically.
/// - Auto-pruned: the current file is size-capped and rolls once; old
///   roll files beyond a small count, and any file older than the
///   retention window, are deleted.
enum AppLogger {
    static let enabledKey = "diagnostic_logging_enabled"

    private static let maxFileBytes = 512 * 1024            // 512 KB per file
    private static let maxRollCount = 2                     // keep app.log + two rolled files
    private static let retention: TimeInterval = 7 * 24 * 3600 // 7 days
    private static let pruneInterval: TimeInterval = 10 * 60
    // Accessed only on the logger queue; no maintenance timer is needed.
    private static var lastPruneUptime: TimeInterval?

    private static let queue = DispatchQueue(label: "com.han1meviewer.applogger")
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static var isEnabled: Bool {
        // Default ON so a log already exists when the user hits a bug.
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// Evaluate the message only when enabled, on the caller's original thread
    /// so actor-isolated player snapshots are never moved onto the file queue.
    static func log(_ message: @autoclosure () -> String) {
        guard isEnabled else { return }
        let timestamp = Date()
        let resolvedMessage = message()
        queue.async {
            // Recheck on the serial queue so disabling logging also drops
            // breadcrumbs that were queued just before the setting changed.
            guard isEnabled else { return }
            let line = "[\(isoFormatter.string(from: timestamp))] \(redact(resolvedMessage))\n"
            pruneOldFiles()
            appendAndRotate(line)
        }
    }

#if LOGGER_TESTING
    /// Isolates behavior tests from the user's Documents/Logs directory.
    private static var testLogsDirectory: URL?

    static func setLogsDirectoryForTesting(_ directory: URL?) {
        testLogsDirectory = directory
    }
#endif

    /// Directory shown in Files → On My iPhone/iPad → Han1meViewer → Logs.
    static func logsDirectory() -> URL {
#if LOGGER_TESTING
        let dir = testLogsDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs", isDirectory: true)
#else
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Logs", isDirectory: true)
#endif
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Creates one stable snapshot of all retained logs for the system share UI.
    /// Running on the logger's serial queue ensures queued writes finish before
    /// the snapshot is read, without blocking the main thread.
    static func prepareExportFile(completion: @escaping (URL?) -> Void) {
        queue.async {
            pruneOldFiles(force: true)
            let fileManager = FileManager.default
            let orderedURLs = (0...maxRollCount).reversed().map { index in
                index == 0 ? currentFileURL : rolledFileURL(index)
            }
            let sections = orderedURLs.compactMap { url -> String? in
                guard fileManager.fileExists(atPath: url.path),
                      let data = try? Data(contentsOf: url),
                      let contents = String(data: data, encoding: .utf8),
                      !contents.isEmpty else {
                    return nil
                }
                return "===== \(url.lastPathComponent) =====\n\(redact(contents))"
            }

            guard !sections.isEmpty else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            let destination = fileManager.temporaryDirectory
                .appendingPathComponent("Han1meViewer-logs-\(UUID().uuidString)")
                .appendingPathExtension("txt")
            do {
                try sections.joined(separator: "\n\n").write(
                    to: destination,
                    atomically: true,
                    encoding: .utf8
                )
                DispatchQueue.main.async { completion(destination) }
            } catch {
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    /// Clears every diagnostic log file.
    static func clear(completion: (() -> Void)? = nil) {
        queue.async {
            let dir = logsDirectory()
            let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for url in urls { try? FileManager.default.removeItem(at: url) }
            if let completion {
                DispatchQueue.main.async(execute: completion)
            }
        }
    }

    /// Removes a temporary export after the system share sheet is dismissed.
    static func removeExportFile(at url: URL) {
        guard url.isFileURL,
              url.deletingLastPathComponent().standardizedFileURL == FileManager.default.temporaryDirectory.standardizedFileURL,
              url.lastPathComponent.hasPrefix("Han1meViewer-logs-") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Approximate total size of the logs on disk (for the settings row).
    static func totalSizeBytes() -> Int {
        let dir = logsDirectory()
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.reduce(0) { sum, url in
            sum + ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    // MARK: - Internals

    private static var currentFileURL: URL {
        logsDirectory().appendingPathComponent("app.log")
    }

    private static func rolledFileURL(_ index: Int) -> URL {
        logsDirectory().appendingPathComponent("app.\(index).log")
    }

    private static func appendAndRotate(_ line: String) {
        let url = currentFileURL
        let fm = FileManager.default

        // Rotate if the current file would exceed the cap.
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxFileBytes {
            // Shift app.(n-1).log -> app.n.log, then app.log -> app.1.log
            for i in stride(from: maxRollCount - 1, through: 1, by: -1) {
                let from = rolledFileURL(i)
                let to = rolledFileURL(i + 1)
                if fm.fileExists(atPath: from.path) {
                    try? fm.removeItem(at: to)
                    try? fm.moveItem(at: from, to: to)
                }
            }
            try? fm.removeItem(at: rolledFileURL(1))
            try? fm.moveItem(at: url, to: rolledFileURL(1))
        }

        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func pruneOldFiles(force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if !force, let lastPruneUptime, now - lastPruneUptime < pruneInterval { return }
        lastPruneUptime = now
        let dir = logsDirectory()
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let cutoff = Date().addingTimeInterval(-retention)
        for url in urls {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if modified < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    // MARK: - Redaction

    private static let emailRegex = try? NSRegularExpression(
        pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#
    )
    /// Long hex / base64-ish runs (cookies, CSRF tokens, session ids).
    private static let tokenRegex = try? NSRegularExpression(
        pattern: #"[A-Za-z0-9+/=_-]{24,}"#
    )
    /// Cookie / token query params or header-ish key=value pairs.
    private static let kvSecretRegex = try? NSRegularExpression(
        pattern: #"(?i)(cookie|token|session|csrf|authorization|password|_token|xsrf)([=:]\s*)\S+"#
    )

    /// Entire header values can contain spaces and several short cookies.
    private static let headerSecretRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(authorization|proxy-authorization|cookie|set-cookie)\s*:\s*[^\r\n]*"#
    )
    /// Never export signed media URLs, user-info credentials, or local paths.
    private static let urlRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(?:https?|file)://[^\s<>\"']+"#
    )

    private static func redact(_ input: String) -> String {
        var s = input
        let full = { (str: String) in NSRange(str.startIndex..<str.endIndex, in: str) }
        if let r = headerSecretRegex {
            s = r.stringByReplacingMatches(in: s, range: full(s), withTemplate: "$1: ***")
        }
        if let r = urlRegex {
            s = r.stringByReplacingMatches(in: s, range: full(s), withTemplate: "[URL]")
        }
        if let r = kvSecretRegex {
            s = r.stringByReplacingMatches(in: s, range: full(s), withTemplate: "$1$2***")
        }
        if let r = emailRegex {
            s = r.stringByReplacingMatches(in: s, range: full(s), withTemplate: "***@***")
        }
        if let r = tokenRegex {
            s = r.stringByReplacingMatches(in: s, range: full(s), withTemplate: "***")
        }
        return s
    }
}

extension View {
    /// Logs a screen-appearance breadcrumb when this view appears. Use a
    /// short, non-sensitive label (screen name + maybe a video code).
    func logScreen(_ name: String) -> some View {
        onAppear { AppLogger.log("screen: \(name)") }
    }
}
