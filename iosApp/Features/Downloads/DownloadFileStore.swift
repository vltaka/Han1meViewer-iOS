import Foundation

/// Owns every on-disk path and resume-data mutation used by downloads.
enum DownloadFileStore {
    static func downloadsRoot() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func videoURL(videoCode: String, quality: String) -> URL {
        downloadsRoot().appendingPathComponent("\(videoCode)_\(quality).mp4")
    }

    static func resumeDataURL(videoCode: String, quality: String) -> URL {
        downloadsRoot().appendingPathComponent("\(videoCode)_\(quality).resume")
    }

    static func coverURL(videoCode: String, quality: String) -> URL {
        downloadsRoot().appendingPathComponent("\(videoCode)_\(quality).cover")
    }

    static func consumeResumeData(videoCode: String, quality: String) -> Data? {
        let url = resumeDataURL(videoCode: videoCode, quality: quality)
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.removeItem(at: url)
        return data
    }

    static func saveResumeData(_ data: Data, videoCode: String, quality: String) {
        try? data.write(to: resumeDataURL(videoCode: videoCode, quality: quality), options: .atomic)
    }

    /// URLSession removes its temporary file after the delegate returns. Keep
    /// a task-specific copy until the manager can validate the current task.
    static func stageDownload(from location: URL, response: URLResponse?) throws -> URL {
        guard let response = response as? HTTPURLResponse,
              (200...299).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let mime = response.mimeType?.lowercased() ?? ""
        guard !mime.hasPrefix("text/"),
              !["application/json", "application/xhtml+xml", "application/vnd.apple.mpegurl", "application/x-mpegurl"].contains(mime) else {
            throw URLError(.cannotDecodeContentData)
        }
        let size = (try FileManager.default.attributesOfItem(atPath: location.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else { throw URLError(.zeroByteResource) }
        let staged = FileManager.default.temporaryDirectory.appendingPathComponent("download-\(UUID().uuidString).pending")
        try FileManager.default.copyItem(at: location, to: staged)
        return staged
    }

    /// Commit only an accepted current task, preserving an old file if the
    /// replacement cannot be saved (for example, if the disk is full).
    static func commitDownload(from staged: URL, to destination: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: staged)
        } else {
            try FileManager.default.moveItem(at: staged, to: destination)
        }
    }

    static func removeFiles(videoCode: String, quality: String) {
        let urls = [
            videoURL(videoCode: videoCode, quality: quality),
            resumeDataURL(videoCode: videoCode, quality: quality),
            coverURL(videoCode: videoCode, quality: quality),
        ]
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
    }
}
