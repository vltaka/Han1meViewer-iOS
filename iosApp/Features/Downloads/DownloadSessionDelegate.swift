import Foundation

/// URLSession's default delegate queue is serial. Stage each result there,
/// then let the main-actor manager decide whether that task is still current.
final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate {
    private weak var manager: DownloadManager?
    private var stagedResults: [Int: Result<URL, NSError>] = [:]

    init(manager: DownloadManager) {
        self.manager = manager
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let key = downloadTask.taskDescription else { return }
        let taskIdentifier = downloadTask.taskIdentifier
        Task { @MainActor [weak manager] in
            manager?.handleProgress(
                key: key,
                taskIdentifier: taskIdentifier,
                totalBytesWritten: totalBytesWritten,
                totalBytesExpectedToWrite: totalBytesExpectedToWrite
            )
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        do {
            let staged = try DownloadFileStore.stageDownload(from: location, response: downloadTask.response)
            stagedResults[downloadTask.taskIdentifier] = .success(staged)
        } catch {
            stagedResults[downloadTask.taskIdentifier] = .failure(error as NSError)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        let result = stagedResults.removeValue(forKey: task.taskIdentifier)
        var stagedFile: URL?
        var completionError = error as NSError?
        switch result {
        case .some(.success(let url)):
            stagedFile = url
        case .some(.failure(let error)):
            completionError = completionError ?? error
        case nil:
            completionError = completionError ?? (URLError(.cannotCreateFile) as NSError)
        }
        guard let key = task.taskDescription else {
            if let stagedFile { try? FileManager.default.removeItem(at: stagedFile) }
            return
        }
        let taskIdentifier = task.taskIdentifier
        let httpStatus = (task.response as? HTTPURLResponse)?.statusCode
        // Capture immutable values before crossing into the main actor.
        let file = stagedFile
        let failure = completionError
        Task { @MainActor [weak manager] in
            defer { if let file { try? FileManager.default.removeItem(at: file) } }
            manager?.handleCompletion(
                key: key,
                taskIdentifier: taskIdentifier,
                httpStatus: httpStatus,
                error: failure,
                stagedFile: file
            )
        }
    }
}
