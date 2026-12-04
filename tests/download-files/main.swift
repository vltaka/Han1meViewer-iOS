import Foundation

func expectFailure(_ message: String, _ operation: () throws -> Void) {
    do {
        try operation()
        fatalError(message)
    } catch { }
}

let files = FileManager.default
let directory = files.temporaryDirectory.appendingPathComponent("download-files-test-\(UUID().uuidString)", isDirectory: true)
try files.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? files.removeItem(at: directory) }
let incoming = directory.appendingPathComponent("incoming.mp4")
let destination = directory.appendingPathComponent("saved.mp4")
let payload = Data([0, 0, 0, 20, 102, 116, 121, 112, 105, 115, 111, 109])
try payload.write(to: incoming)
let url = URL(string: "https://example.invalid/video.mp4")!
func response(_ status: Int, _ mime: String) -> HTTPURLResponse {
    HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime])!
}

// Error bodies must never become a finished video, even if URLSession reports
// no transport error. Check status before touching the existing saved file.
for status in [403, 404, 410, 500] {
    expectFailure("HTTP \(status) must fail") {
        _ = try DownloadFileStore.stageDownload(from: incoming, response: response(status, "video/mp4"))
    }
}
for mime in ["text/html", "application/json", "application/vnd.apple.mpegurl"] {
    expectFailure("A \(mime) response must not be saved as a video") {
        _ = try DownloadFileStore.stageDownload(from: incoming, response: response(200, mime))
    }
}
let empty = directory.appendingPathComponent("empty")
try Data().write(to: empty)
expectFailure("Empty transfers must fail") {
    _ = try DownloadFileStore.stageDownload(from: empty, response: response(200, "video/mp4"))
}

// A delegate-owned temporary file may disappear before the main actor runs.
// Its staged copy must remain usable, and a resumed 206 response is valid.
let staged = try DownloadFileStore.stageDownload(from: incoming, response: response(206, "video/mp4"))
defer { try? files.removeItem(at: staged) }
try files.removeItem(at: incoming)
try DownloadFileStore.commitDownload(from: staged, to: destination)
let committedPayload = try Data(contentsOf: destination)
precondition(committedPayload == payload)

let oldPayload = try Data(contentsOf: destination)
let missing = directory.appendingPathComponent("missing")
expectFailure("A failed replacement must not delete the saved video") {
    try DownloadFileStore.commitDownload(from: missing, to: destination)
}
let payloadAfterFailure = try Data(contentsOf: destination)
precondition(payloadAfterFailure == oldPayload)

let replacement = directory.appendingPathComponent("replacement")
let newPayload = Data([1, 2, 3, 4])
try newPayload.write(to: replacement)
try DownloadFileStore.commitDownload(from: replacement, to: destination)
let replacementPayload = try Data(contentsOf: destination)
precondition(replacementPayload == newPayload)
// Both legacy absolute rows and new relative rows resolve in the current container.
for persistedPath in ["/old-container/Application Support/Downloads/old.mp4", "old.mp4"] {
    let item = DownloadUIItem(
        videoCode: "container-migration-regression", quality: "720p", title: "test", coverUrl: nil,
        localPath: persistedPath, totalBytes: 0, downloadedBytes: 0, state: .finished, addedAtEpochMillis: 0
    )
    precondition(item.localFileURL == DownloadFileStore.videoURL(videoCode: item.videoCode, quality: item.quality))
    precondition(!item.localFileURL.path.contains("old-container"))
}
print("Download files: HTTP errors, content types, empty files, staged lifetime, replacement and container migration passed")
