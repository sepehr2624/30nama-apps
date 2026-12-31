import SwiftUI

/// Every title under one heading (movies, a genre), as a wall of posters that grows as it is scrolled.
struct CatalogView: View {
    let slug: String
    let title: String

    @Environment(AppModel.self) private var app
    @Environment(\.loc) private var loc

    @State private var results = CatalogResults()
    @State private var status: AirStatus?
    @State private var miniseries: Bool
    @State private var sort = Sort.updated
    @State private var filter = Filter()
    @State private var options: FilterOptions?

    init(slug: String, title: String) {
        self.slug = slug
        self.title = title
        _miniseries = State(initialValue: slug == "miniseries")
    }

    private var seriesShelf: Bool { slug == "series" || slug == "miniseries" }
    private var archive: String {
        guard seriesShelf else { return slug }
        return miniseries ? "miniseries" : "series"
    }
    private var type: String? {
        ["movies": "movie", "series": "series", "miniseries": "miniseries", "anime": "anime"][archive]
    }

    private var request: CatalogRequest {
        let source: CatalogRequest.Source
        if sort == .newest, let type {
            source = .newest(kind: type, genre: filter.genre)
        } else if filter.isEmpty && sort != .imdb {
            source = .archive(slug: archive, sort: sort.rawValue)
        } else {
            source = .advanced(parameters: filter.parameters(type: type), sort: sort.rawValue)
        }
        return CatalogRequest(source: source, filter: CatalogFilter(status: status), version: app.contentVersion)
    }

    /// The orders 30nama's app API keeps to, and "newest". The app API has no newest: any order
    /// it does not know brings one fixed list, which was shown as "newest" until 1.2.4. The
    /// website's own API has it, by post id, so it is offered when the build has the site's key.
    /// Recently updated is the website's own first choice.
    /// By IMDb's score too (issue #2): through the advanced search even with no filter, as the
    /// archive knows only update and favorite.
    enum Sort: String, CaseIterable {
        case updated = "update", newest = "id", popular = "favorite", imdb = "imdb-rate"

        var label: S? {
            switch self {
            case .popular: return .popular
            case .updated: return .updated
            case .newest: return .newest
            // IMDb's own name, untranslated, as in the advanced search.
            case .imdb: return nil
            }
        }
    }

    private var sorts: [Sort] {
        Sort.allCases.filter {
            if $0 == .newest { return type != nil && app.api.hasSite && !miniseries && status == nil }
            return $0 != .imdb || type != nil
        }
    }

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    if seriesShelf { seriesFilters }
                    if type != nil, let options { filters(options) }
                    CatalogGrid(results: results)
                }
                .padding(.horizontal, Mac.edge)
                .padding(.top, 96)
                .padding(.bottom, 60)
            }
            .scrollIndicators(.never)
        }
        .task(id: request) {
            results.reset(request)
            await results.loadNext(api: app.api)
        }
        .task(id: app.contentVersion) {
            if type != nil { options = try? await app.filterOptions() }
        }
        // What the newest list cannot narrow by is let go, not kept and silently ignored.
        .onChange(of: sort) { _, sort in
            if sort == .newest { filter = Filter(genre: filter.genre) }
        }
    }

    private var seriesFilters: some View {
        FlowLayout(spacing: 8) {
            PillChoice(title: loc(.series), selected: !miniseries) { miniseries = false }
            PillChoice(title: loc(.miniseries), selected: miniseries) {
                if sort == .newest { sort = .updated }
                miniseries = true
            }
            Rectangle().fill(Theme.text3.opacity(0.5)).frame(width: 1, height: 22).padding(.horizontal, 5)
            PillChoice(title: loc(.allChoices), selected: status == nil) { status = nil }
            ForEach(AirStatus.allCases, id: \.self) { value in
                PillChoice(title: loc(value.label), selected: status == value) {
                    if sort == .newest { sort = .updated }
                    status = value
                }
            }
        }
    }

    /// Genre, country, lowest score and decade. With any of them set, the wall is filled by
    /// 30nama's advanced search instead of the plain archive.
    private func filters(_ options: FilterOptions) -> some View {
        HStack(spacing: 8) {
            FilterMenu(title: loc(.genres), choices: options.genres, selection: $filter.genre)
            // The site's newest list narrows by genre only.
            if sort != .newest {
                FilterMenu(title: loc(.country), choices: options.countries, selection: $filter.country)
                FilterMenu(title: loc(.minScore), choices: options.scores, selection: $filter.score)
                FilterMenu(title: loc(.decade),
                           choices: options.decades.map { FilterOptions.Choice(name: loc.num("\($0)–\($0 + 9)"), value: "\($0)") },
                           selection: Binding(get: { filter.decade.map(String.init) }, set: { filter.decade = $0.flatMap(Int.init) }))
            }
            if !filter.isEmpty || status != nil {
                Button {
                    filter = Filter()
                    status = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(Theme.text3)
                }
                .buttonStyle(.plain)
                .help(loc(.reset))
                .accessibilityLabel(loc(.reset))
            }
            Spacer(minLength: 0)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(seriesShelf ? loc(miniseries ? .miniseries : .series) : title).font(.app(34, .bold)).foregroundStyle(Theme.text1)
            if let total = results.pages.total {
                Text("\(Fmt.count(total, lang: loc.lang)) \(loc(.results))")
                    .font(.app(15, .medium))
                    .foregroundStyle(Theme.text3)
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                ForEach(sorts, id: \.self) { option in
                    PillChoice(title: option.label.map { loc($0) } ?? "IMDb", selected: sort == option) { sort = option }
                }
            }
        }
    }

}

/// One filter: a pill that names the choice made, and opens the list of choices.
struct FilterMenu: View {
    let title: String
    let choices: [FilterOptions.Choice]
    @Binding var selection: String?

    @Environment(\.loc) private var loc
    @State private var hovering = false

    private var chosen: FilterOptions.Choice? { choices.first { $0.value == selection } }

    var body: some View {
        SwiftUI.Menu {
            Picker(title, selection: $selection) {
                Text(loc(.allChoices)).tag(String?.none)
                ForEach(choices) { choice in
                    Text(choice.name).tag(Optional(choice.value))
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(chosen.map { "\(title): \($0.name)" } ?? title).font(.app(13, .semibold))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.6)
            }
            .foregroundStyle(chosen != nil ? Theme.focusInk : Theme.text1)
            .padding(.horizontal, 13)
            .frame(height: 30)
            .background(Capsule(style: .continuous).fill(chosen != nil ? Color.white : Color.white.opacity(hovering ? 0.2 : 0.1)))
            .contentShape(Capsule(style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
    }
}

/// Genres and categories as tiles; each opens its own wall of posters.
struct BrowseView: View {
    @Environment(AppModel.self) private var app
    @Environment(MacNav.self) private var nav
    @Environment(\.loc) private var loc

    @State private var menu: Menu?
    @State private var failed = false

    private let columns = [GridItem(.adaptive(minimum: 210, maximum: 300), spacing: 16)]

    var body: some View {
        ZStack {
            AmbientBackground()
            if let menu {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 34) {
                        // What only the 30nama website has, through its own API.
                        if app.api.hasSite {
                            HStack(spacing: 16) {
                                SiteTile(title: loc(.weeklySchedule), symbol: "calendar") { nav.open(.schedule) }
                                SiteTile(title: loc(.topLists), symbol: "trophy") { nav.open(.topLists) }
                                SiteTile(title: loc(.news), symbol: "newspaper") { nav.open(.news) }
                            }
                        }
                        if !menu.genres.isEmpty { group(loc(.genres), menu.genres) }
                        if !menu.categories.isEmpty { group(loc(.categories), menu.categories) }
                    }
                    .padding(.horizontal, Mac.edge)
                    .padding(.top, 96)
                    .padding(.bottom, 60)
                }
                .scrollIndicators(.never)
            } else if failed {
                ErrorState { Task { await load() } }
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .task(id: app.contentVersion) { await load() }
    }

    private func group(_ title: String, _ entries: [MenuEntry]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.app(26, .bold)).foregroundStyle(Theme.text1)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                ForEach(entries) { entry in
                    BrowseTile(entry: entry) { nav.open(.catalog(slug: entry.slug, title: entry.name)) }
                }
            }
        }
    }

    private func load() async {
        failed = false
        do {
            menu = try await app.menu()
        } catch {
            if menu == nil { failed = true }
        }
    }
}

private struct BrowseTile: View {
    let entry: MenuEntry
    let action: () -> Void

    @Environment(\.loc) private var loc
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                Theme.surface2
                RemoteImage(url: entry.thumb ?? entry.full, maxPixel: Int(300 * Display.scale))
                LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).font(.app(17, .bold)).foregroundStyle(.white).lineLimit(1)
                    if let count = entry.count, count > 0 {
                        Text("\(Fmt.count(count, lang: loc.lang)) \(loc(.results))").font(.app(12, .medium)).foregroundStyle(.white.opacity(0.7))
                    }
                }
                .padding(12)
            }
            .frame(height: 118)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.white.opacity(hovering ? 0.9 : 0.08), lineWidth: hovering ? 2 : 1) }
            .scaleEffect(hovering ? 1.03 : 1)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.focusSpring, value: hovering)
    }
}

/// Search as you type, with what is popular standing in while there is nothing to show.
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(MacNav.self) private var nav
    @Environment(\.loc) private var loc

    @State private var query = ""
    @State private var results = CatalogResults()
    @State private var popular: [Post] = []
    @State private var filter = CatalogFilter()
    @State private var note: String?
    @FocusState private var typing: Bool
    /// Only what can be watched here and now, as 30nama's own apps offer.
    @AppStorage("searchStreamOnly") private var streamOnly = false

    private let columns = [GridItem(.adaptive(minimum: Mac.posterWidth, maximum: Mac.posterWidth + 40), spacing: 20)]

    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var request: CatalogRequest {
        CatalogRequest(source: .search(text: text, streamOnly: streamOnly), filter: filter, version: app.contentVersion)
    }

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(spacing: 14) {
                        field
                        HStack(spacing: 8) {
                            if text.count >= 2 {
                                FilterMenu(title: loc(.kind), choices: [Post.Kind.movie, .series, .anime].map {
                                    FilterOptions.Choice(name: loc.kind($0), value: $0.rawValue)
                                }, selection: Binding(get: { filter.kind?.rawValue }, set: { value in
                                    filter.kind = value.flatMap(Post.Kind.init(rawValue:))
                                    if filter.kind == .movie { filter.status = nil }
                                }))
                                if filter.kind != .movie { StatusMenu(status: $filter.status) }
                                if !filter.isEmpty {
                                    Button { filter = CatalogFilter() } label: { Image(systemName: "xmark.circle.fill") }
                                        .buttonStyle(.plain).accessibilityLabel(loc(.reset))
                                }
                            }
                            PillChoice(title: loc(.streamOnly), selected: streamOnly) { streamOnly.toggle() }
                            Button { nav.open(.advancedSearch()) } label: {
                                Label(loc(.advancedSearch), systemImage: "slider.horizontal.3")
                            }
                            .buttonStyle(GlassButtonStyle(height: 30))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    if let note {
                        Text(note).font(.app(16, .medium)).foregroundStyle(Theme.text2)
                    }
                    if !popular.isEmpty {
                        Text(loc(.popularNow)).font(.app(22, .bold)).foregroundStyle(Theme.text1)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 26) {
                            ForEach(popular) { post in
                                PosterCard(post: post) { nav.open(post) }
                            }
                        }
                    } else if results.request != nil {
                        if !results.pages.posts.isEmpty {
                            Text(loc(.topResults)).font(.app(22, .bold)).foregroundStyle(Theme.text1)
                        }
                        CatalogGrid(results: results)
                    }
                }
                .padding(.horizontal, Mac.edge)
                .padding(.top, 96)
                .padding(.bottom, 60)
            }
            .scrollIndicators(.never)
        }
        .task(id: request) { await run() }
        .onChange(of: text) { _, value in
            if value.isEmpty { filter = CatalogFilter() }
        }
        .onAppear { typing = true }
    }

    private var field: some View {
        HStack(spacing: 12) {
            if results.loading {
                ProgressView().controlSize(.small).frame(width: 20)
            } else {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text3).frame(width: 20)
            }
            TextField(loc(.searchPrompt), text: $query)
                .textFieldStyle(.plain)
                .font(.app(19, .medium))
                .foregroundStyle(Theme.text1)
                .focused($typing)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(Theme.text3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loc(.clearSearch))
            }
        }
        .padding(.horizontal, 20)
        // Left to right in every language: titles are searched by their English names.
        .environment(\.layoutDirection, .leftToRight)
        .frame(height: 54)
        .frame(maxWidth: 640)
        .glass(Capsule(style: .continuous))
    }

    private func run() async {
        let asked = request
        results.reset(nil)
        note = nil
        popular = []
        guard text.count >= 2 else {
            await showPopular(note: nil)
            return
        }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled, asked == request else { return }
        results.reset(asked)
        await results.loadNext(api: app.api)
        guard !Task.isCancelled, asked == request, filter.isEmpty, results.pages.posts.isEmpty else { return }
        if results.failed {
            await showPopular(note: "\(loc(.error)). \(loc(.tryAgain))")
        } else if results.pages.nextPage == nil {
            await showPopular(note: "\(loc(.nothingFor)) «\(text)»")
        }
    }

    /// With nothing to show for the query, offer what is popular instead of an empty screen.
    private func showPopular(note: String?) async {
        let feed = try? await app.home()
        guard !Task.isCancelled else { return }
        self.note = note
        results.reset(nil)
        let suggested = feed?.posts("suggested") ?? []
        popular = Array((suggested.isEmpty ? feed?.posts("movies") ?? [] : suggested).prefix(24))
    }
}
