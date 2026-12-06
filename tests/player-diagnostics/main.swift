import Foundation
import Darwin

private enum TestFailure: Error, CustomStringConvertible {
    case assertion(String)

    var description: String {
        switch self {
        case .assertion(let message): return message
        }
    }
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw TestFailure.assertion(message) }
}

@MainActor
private func exportSnapshot() async -> URL? {
    await withCheckedContinuation { continuation in
        AppLogger.prepareExportFile { url in
            continuation.resume(returning: url)
        }
    }
}

@MainActor
private func clearLogs() async {
    await withCheckedContinuation { continuation in
        AppLogger.clear {
            continuation.resume()
        }
    }
}

@MainActor
private func runLoggerExportBehaviorTests() async throws {
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory
        .appendingPathComponent("Han1meViewer-logger-tests-\(UUID().uuidString)", isDirectory: true)
    try expect(!fileManager.fileExists(atPath: root.path), "Refusing to reuse an existing test directory")
    try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    let logsDirectory = root.appendingPathComponent("Logs", isDirectory: true)
    let oldLoggingSetting = UserDefaults.standard.object(forKey: AppLogger.enabledKey) as? Bool
    var exportURL: URL?

    defer {
        if let exportURL { AppLogger.removeExportFile(at: exportURL) }
        AppLogger.setLogsDirectoryForTesting(nil)
        if let oldLoggingSetting {
            UserDefaults.standard.set(oldLoggingSetting, forKey: AppLogger.enabledKey)
        } else {
            UserDefaults.standard.removeObject(forKey: AppLogger.enabledKey)
        }
        try? fileManager.removeItem(at: root)
    }

    AppLogger.setLogsDirectoryForTesting(logsDirectory)
    UserDefaults.standard.set(true, forKey: AppLogger.enabledKey)
    let isolatedDirectory = AppLogger.logsDirectory()
    try expect(isolatedDirectory == logsDirectory, "Logger must use the isolated test directory")
    // Seed unredacted legacy data to exercise export-time redaction as well
    // as the redaction performed by new log writes.
    try Data("legacy-export\nAuthorization: Bearer legacy-secret\nlegacy-url https://legacy.example/video?token=old-secret\n".utf8)
        .write(to: isolatedDirectory.appendingPathComponent("app.log"))

    // These writes and snapshot request are queued in order on the production
    // logger queue, so the first snapshot must include every prior breadcrumb.
    AppLogger.log("queued-before-export")
    // Include full-width object identities: diagnostic breadcrumbs must survive
    // both write-time and export-time redaction without weakening secret rules.
    let playbackTrace = [
        "player trace event=progress diag=v1 up=123456.789 av=0x123456789abcdef0 item=0x223456789abcdef0 raw=22.125 itemt=22.125 wrap=24.5 cb=24.5",
        "player seek kind=user stage=req src=double-tap gen=42 lyr=0x323456789abcdef0 target=22.0",
        "player seek kind=resume stage=done attempt=2 ok=false live=false",
        "player output event=add-pre oid=0x423456789abcdef0 rnd=0x523456789abcdef0",
        "player lifecycle event=capture scene=inactive"
    ]
    for line in playbackTrace { AppLogger.log(line) }
    AppLogger.log("Authorization: Bearer very-private authorization value")
    AppLogger.log("Cookie: session=private-cookie-value; another=private-cookie-two")
    AppLogger.log("account=viewer@example.com url=https://private.example/video?token=private-video-token-123456")

    // Each payload exceeds the production 512 KiB cap. The next write rotates
    // it; a third marker forces the older rolled file to shift to app.2.log.
    let oversizedPayload = String(repeating: "padding ", count: 80_000)
    try expect(oversizedPayload.utf8.count > 512 * 1024, "Rotation fixture must exceed the production file cap")
    AppLogger.log("roll-A-start \(oversizedPayload)")
    AppLogger.log("roll-B-start \(oversizedPayload)")
    AppLogger.log("queued-after-rotation")

    guard let snapshot = await exportSnapshot() else {
        throw TestFailure.assertion("Expected a merged log export snapshot")
    }
    exportURL = snapshot
    try expect(snapshot.pathExtension == "txt", "Export must be a plain-text file")
    try expect(
        snapshot.deletingLastPathComponent().standardizedFileURL == fileManager.temporaryDirectory.standardizedFileURL,
        "Export must be a stable temporary snapshot, not the live Logs directory"
    )

    let data = try Data(contentsOf: snapshot)
    guard let contents = String(data: data, encoding: .utf8) else {
        throw TestFailure.assertion("Export snapshot must be UTF-8")
    }
    try expect(contents.contains("===== app.2.log ====="), "Export must include the oldest retained roll")
    try expect(contents.contains("===== app.1.log ====="), "Export must include the most recent roll")
    try expect(contents.contains("===== app.log ====="), "Export must include the current log")
    try expect(contents.contains("queued-before-export"), "Serial queue must flush earlier writes before snapshot")
    try expect(contents.contains("queued-after-rotation"), "Snapshot must include the latest current log")
    for line in playbackTrace {
        try expect(contents.contains(line), "Export must preserve non-secret playback diagnostics: \(line)")
    }

    guard let firstMarker = contents.range(of: "queued-before-export"),
          let secondMarker = contents.range(of: "roll-A-start"),
          let thirdMarker = contents.range(of: "roll-B-start"),
          let lastMarker = contents.range(of: "queued-after-rotation") else {
        throw TestFailure.assertion("Expected markers from all retained log generations")
    }
    try expect(firstMarker.lowerBound < secondMarker.lowerBound, "Oldest retained log must come first")
    try expect(secondMarker.lowerBound < thirdMarker.lowerBound, "Rolled logs must remain chronological")
    try expect(thirdMarker.lowerBound < lastMarker.lowerBound, "Current log must follow rolled logs")

    for secret in [
        "very-private authorization value", "private-cookie-value", "private-cookie-two",
        "viewer@example.com", "private.example", "private-video-token-123456",
        "legacy-secret", "legacy.example", "old-secret"
    ] {
        try expect(!contents.contains(secret), "Export must redact sensitive content: \(secret)")
    }

    let unrelatedFile = root.appendingPathComponent("do-not-delete.txt")
    try Data("keep".utf8).write(to: unrelatedFile)
    AppLogger.removeExportFile(at: unrelatedFile)
    try expect(fileManager.fileExists(atPath: unrelatedFile.path), "Cleanup must reject files outside its export namespace")

    AppLogger.removeExportFile(at: snapshot)
    exportURL = nil
    try expect(!fileManager.fileExists(atPath: snapshot.path), "Completed share snapshot must be removed")

    await clearLogs()
    try expect(AppLogger.totalSizeBytes() == 0, "Clear must finish before its completion callback")
    let emptySnapshot = await exportSnapshot()
    try expect(emptySnapshot == nil, "An empty log directory must not produce an export")

    var messageEvaluations = 0
    func makeMessage(_ marker: String) -> String {
        messageEvaluations += 1
        return marker
    }
    UserDefaults.standard.set(false, forKey: AppLogger.enabledKey)
    AppLogger.log(makeMessage("disabled-marker"))
    try expect(messageEvaluations == 0, "Disabled logging must not evaluate its message or diagnostic snapshots")
    let disabledSnapshot = await exportSnapshot()
    if let disabledSnapshot { exportURL = disabledSnapshot }
    try expect(disabledSnapshot == nil, "Disabled logging must not create a log file")

    UserDefaults.standard.set(true, forKey: AppLogger.enabledKey)
    AppLogger.log(makeMessage("enabled-again"))
    try expect(messageEvaluations == 1, "Enabled logging must evaluate its message exactly once on the calling actor")
    guard let resumedSnapshot = await exportSnapshot() else {
        throw TestFailure.assertion("Logging must resume after being enabled again")
    }
    exportURL = resumedSnapshot
    let resumedContents = try String(contentsOf: resumedSnapshot, encoding: .utf8)
    try expect(resumedContents.contains("enabled-again"), "Re-enabled logging must include new writes")
    try expect(!resumedContents.contains("disabled-marker"), "Disabled writes must never be retained")
    AppLogger.removeExportFile(at: resumedSnapshot)
    exportURL = nil
    await clearLogs()

    // A recent export already ran maintenance. Export must still remove files
    // that expire before the next scheduled scan, even when logging is off.
    let expiredLog = logsDirectory.appendingPathComponent("app.1.log")
    try Data("expired-marker\n".utf8).write(to: expiredLog)
    try fileManager.setAttributes(
        [.modificationDate: Date(timeIntervalSinceNow: -8 * 24 * 3600)],
        ofItemAtPath: expiredLog.path
    )
    UserDefaults.standard.set(false, forKey: AppLogger.enabledKey)
    let expiredSnapshot = await exportSnapshot()
    if let expiredSnapshot { exportURL = expiredSnapshot }
    try expect(expiredSnapshot == nil, "Export must force retention cleanup despite the maintenance throttle")
    try expect(!fileManager.fileExists(atPath: expiredLog.path), "Expired logs must be removed before export")

    print("Logger export behavior tests passed (queue ordering, rolling merge, redaction, lazy messages, disabled logging, forced retention cleanup).")
}

@main
private enum LoggerExportBehaviorTests {
    @MainActor
    static func main() async {
        do {
            try await runLoggerExportBehaviorTests()
        } catch {
            print("Logger export behavior tests failed: \(error)")
            exit(EXIT_FAILURE)
        }
    }
}
