import Foundation

struct SearchLaunchRequest: Equatable, Identifiable {
    let id = UUID()
    let sectionKey: String
    let sectionTitle: String
    let keyword: String?
    let moreURL: String?

    init(sectionKey: String, sectionTitle: String, keyword: String? = nil, moreURL: String? = nil) {
        self.sectionKey = sectionKey
        self.sectionTitle = sectionTitle
        self.keyword = keyword
        self.moreURL = moreURL
    }
}
