import SwiftUI

struct CatalogRequest: Equatable {
    enum Source: Equatable {
        case archive(slug: String, sort: String)
        case advanced(parameters: String, sort: String)
        case newest(kind: String, genre: String?)
        case search(text: String, streamOnly: Bool)
    }

    let source: Source
    let filter: CatalogFilter
    let version: Int

    var usesSite: Bool {
        if case .newest = source { return true }
        return false
    }

    func fetch(page: Int, api: APIClient) async throws -> PostPage {
        switch source {
        case .archive(let slug, let sort):
            return PostPage(try await api.get("archive", [
                "slugs": slug, "streamonly": APIClient.streamOnly(true), "page": String(page),
                "orderby": sort, "order": "desc",
            ]))
        case .advanced(let parameters, let sort):
            return PostPage(try await api.get("advanced_search", [
                "parameters": parameters, "page": String(page), "orderby": sort, "order": "DESC",
            ]))
        case .newest(let kind, let genre):
            let path = SiteQuery.newest(kind: kind, genre: genre, streamOnly: true, page: page)
            return PostPage(site: try await api.site(path))
        case .search(let text, let streamOnly):
            return PostPage(try await api.get("search", [
                "query": text, "streamonly": APIClient.streamOnly(streamOnly), "page": String(page),
            ]))
        }
    }
}

@MainActor
@Observable
final class CatalogResults {
    private(set) var pages = CatalogPages()
    private(set) var loading = false
    private(set) var failed = false
    private(set) var request: CatalogRequest?
    @ObservationIgnored private var generation = 0

    func reset(_ request: CatalogRequest?) {
        generation += 1
        self.request = request
        pages = CatalogPages(filter: request?.filter ?? CatalogFilter())
        loading = false
        failed = false
    }

    func loadNext(api: APIClient) async {
        guard let request, !loading, pages.nextPage != nil, !Task.isCancelled else { return }
        let current = generation
        loading = true
        failed = false
        defer { if current == generation { loading = false } }
        do {
            // A rare status can leave entire pages empty. Bound each scan and let the
            // viewer continue explicitly instead of walking the whole archive at once.
            let initialCount = pages.posts.count
            for _ in 0..<3 {
                guard let page = pages.nextPage else { break }
                let next = try await request.fetch(page: page, api: api)
                guard current == generation, !Task.isCancelled else { return }
                pages.append(next, reportsTotal: !request.usesSite)
                if request.filter.isEmpty || pages.posts.count - initialCount >= 12 { break }
            }
        } catch {
            if current == generation, !Task.isCancelled { failed = true }
        }
    }
}

struct CatalogGrid: View {
    let results: CatalogResults
    @Environment(AppModel.self) private var app
    @Environment(MacNav.self) private var nav
    @Environment(\.loc) private var loc
    private let columns = [GridItem(.adaptive(minimum: Mac.posterWidth, maximum: Mac.posterWidth + 40), spacing: 20)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 26) {
            ForEach(results.pages.posts) { post in
                PosterCard(post: post) { nav.open(post) }
                    .onAppear {
                        guard results.pages.filter.isEmpty, !results.failed,
                              results.pages.posts.suffix(Mac.prefetch).contains(where: { $0.id == post.id }) else { return }
                        Task { await results.loadNext(api: app.api) }
                    }
            }
        }
        if results.failed {
            SiteRetry(site: results.request?.usesSite == true) { await results.loadNext(api: app.api) }
        } else if results.loading {
            ProgressView().controlSize(.regular).frame(maxWidth: .infinity).padding(.vertical, 20)
        } else if results.request != nil {
            if results.pages.posts.isEmpty {
                Text(loc(results.pages.nextPage == nil ? .noMatches : .noMatchesYet))
                    .font(.app(16, .medium)).foregroundStyle(Theme.text2).frame(maxWidth: .infinity)
            }
            if results.pages.nextPage != nil {
                Button(loc(.loadMoreResults)) { Task { await results.loadNext(api: app.api) } }
                    .buttonStyle(GlassButtonStyle())
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

struct StatusMenu: View {
    @Binding var status: AirStatus?
    @Environment(\.loc) private var loc

    var body: some View {
        let choices = AirStatus.allCases.map { FilterOptions.Choice(name: loc($0.label), value: $0.rawValue) }
        FilterMenu(title: loc(.status), choices: choices, selection: Binding(
            get: { status?.rawValue }, set: { status = $0.flatMap(AirStatus.init(rawValue:)) }
        ))
    }
}
