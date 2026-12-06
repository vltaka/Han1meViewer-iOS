import Foundation

@MainActor
enum VideoLibraryChangeNotification {
    static let favorites = Notification.Name("Han1meViewer.favoritesDidChange")
    static let onlineWatchHistory = Notification.Name("Han1meViewer.onlineWatchHistoryDidChange")
    static let localWatchHistory = Notification.Name("Han1meViewer.localWatchHistoryDidChange")

    private(set) static var favoritesRevision = 0
    private(set) static var onlineWatchHistoryRevision = 0
    private(set) static var localWatchHistoryRevision = 0

    static func postFavoritesChange(source: AnyObject? = nil) {
        favoritesRevision &+= 1
        NotificationCenter.default.post(name: favorites, object: source)
    }

    static func postOnlineWatchHistoryChange(source: AnyObject? = nil) {
        onlineWatchHistoryRevision &+= 1
        NotificationCenter.default.post(name: onlineWatchHistory, object: source)
    }

    static func postLocalWatchHistoryChange(source: AnyObject? = nil) {
        localWatchHistoryRevision &+= 1
        NotificationCenter.default.post(name: localWatchHistory, object: source)
    }
}
