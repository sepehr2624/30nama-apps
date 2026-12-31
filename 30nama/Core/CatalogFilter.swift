import Foundation

/// The app API supplies English or Persian values, independently of the UI's language.
enum AirStatus: String, CaseIterable {
    case airing, betweenSeasons, ended

    init?(catalogueValue: String?) {
        switch catalogueValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "continuing", "در حال پخش": self = .airing
        case "season end", "پایان فصل": self = .betweenSeasons
        case "ended", "تمام شده", "تمام‌شده": self = .ended
        default: return nil
        }
    }

    var label: S {
        switch self {
        case .airing: return .airing
        case .betweenSeasons: return .betweenSeasons
        case .ended: return .seriesEnded
        }
    }
}

/// Only criteria applied on the device. The service identifies miniseries through its
/// archive slug and advanced type, but calls them "series" in individual search hits.
struct CatalogFilter: Equatable {
    var kind: Post.Kind?
    var status: AirStatus?

    var isEmpty: Bool { kind == nil && status == nil }

    func includes(_ post: Post) -> Bool {
        if let kind, post.kind != kind { return false }
        if let status { return post.isSeries && AirStatus(catalogueValue: post.airStatus) == status }
        return true
    }
}

struct CatalogPages {
    let filter: CatalogFilter
    private(set) var posts: [Post] = []
    private(set) var nextPage: Int? = 1
    private(set) var total: Int?
    private var seen = Set<Int>()

    init(filter: CatalogFilter = CatalogFilter()) { self.filter = filter }

    mutating func append(_ page: PostPage, reportsTotal: Bool = true) {
        guard let requested = nextPage else { return }
        for post in page.posts where filter.includes(post) && seen.insert(post.id).inserted {
            posts.append(post)
        }
        // Some endpoints repeat their last page. Never schedule the same page again.
        nextPage = page.page == requested && page.page < page.pages ? requested + 1 : nil
        if filter.isEmpty {
            total = reportsTotal ? page.total : nil
        } else if nextPage == nil {
            total = posts.count
        }
    }
}
