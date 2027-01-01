import SwiftUI

/// Use TMDB with the user's key, keeping the site's paginated catalog as a fallback.
struct PersonView: View {
    let person: Person

    @Environment(AppModel.self) private var app
    @Environment(MacNav.self) private var nav
    @Environment(\.loc) private var loc

    @State private var profile: PersonProfile?
    @State private var unidentified = false
    @State private var selected: PersonProfile.Work?
    @State private var messages: [String: S] = [:]
    @State private var choices: [Post] = []
    @State private var details: PersonDetails?
    @State private var posts: [Post] = []
    @State private var page = 0
    @State private var pages = 1
    @State private var loading = false
    @State private var failed = false
    @State private var done = false
    @State private var wholeBiography = false

    private let columns = [GridItem(.adaptive(minimum: Mac.posterWidth, maximum: Mac.posterWidth + 40), spacing: 20)]

    private var canUseSite: Bool { app.api.hasSite && (person.siteID != nil || person.imdb != nil) }
    private var key: String? { app.inIran ? nil : TMDBStore.key }

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    if profile != nil || done || !posts.isEmpty {
                        Text(loc(.filmography)).font(.app(22, .bold)).foregroundStyle(Theme.text1)
                    }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 26) {
                        ForEach(profile?.works ?? []) { work in
                            WorkCard(work: work, busy: selected?.id == work.id, message: messages[work.id]) {
                                messages[work.id] = nil
                                selected = work
                            }
                        }
                        ForEach(posts) { post in
                            PosterCard(post: post) { nav.open(post) }
                                .onAppear { if posts.suffix(Mac.prefetch).contains(where: { $0.id == post.id }) { Task { await loadNext() } } }
                        }
                    }
                    footer
                }
                .padding(.horizontal, Mac.edge)
                .padding(.top, 96)
                .padding(.bottom, 60)
            }
            .scrollIndicators(.never)
        }
        .task { await loadProfile() }
        .task(id: selected?.id) {
            if let work = selected { await search(work) }
        }
        .sheet(isPresented: Binding(get: { !choices.isEmpty }, set: { if !$0 { choices = [] } })) {
            VStack(spacing: 16) {
                HStack {
                    Text(loc(.results)).font(.app(20, .bold))
                    Spacer()
                    Button(loc(.close)) { choices = [] }.keyboardShortcut(.cancelAction)
                }
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(choices) { post in
                            PosterCard(post: post) {
                                choices = []
                                nav.open(post)
                            }
                        }
                    }.padding(.vertical, 12)
                }
            }
            .padding(24)
            .frame(width: 600, height: 420)
            .background(Theme.bg0)
            .foregroundStyle(Theme.text1)
        }
    }

    // MARK: Who they are

    /// As the site lays it out: a card at the side with the picture and the facts, and the
    /// biography beside it in a column narrow enough to read.
    private var header: some View {
        HStack(alignment: .top, spacing: 36) {
            card
            VStack(alignment: .leading, spacing: 10) {
                Text(profile?.name ?? details?.name ?? person.name).font(.app(36, .bold)).foregroundStyle(Theme.text1)
                if let persian = details?.persianName, persian != details?.name {
                    Text(persian).font(.app(20, .medium)).foregroundStyle(Theme.text2)
                }
                if let bio = profile?.biography ?? details?.biography, !bio.isEmpty {
                    biography(bio).padding(.top, 14)
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            Spacer(minLength: 0)
        }
        .animation(.easeOut(duration: 0.25), value: details == nil)
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let face = details?.picture ?? person.poster
        return VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Theme.surface2
                Image(systemName: "person.fill").font(.system(size: 54)).foregroundStyle(Theme.text3)
                RemoteImage(url: profile?.photo ?? face?.url(forWidth: 260), blurhash: face?.blurhash,
                            fallback: face?.url(forWidth: 260), maxPixel: Int(260 * Display.scale))
            }
            .frame(width: 260, height: 360)
            .clipped()
            if !facts.isEmpty || details?.imdb != nil {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(facts, id: \.self) { fact in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(fact.label).font(.app(12, .semibold)).foregroundStyle(Theme.text3)
                            Text(fact.value).font(.app(15, .medium)).foregroundStyle(Theme.text1)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let link = details?.imdb {
                        Button { NSWorkspace.shared.open(link) } label: {
                            Label(loc(.imdbProfile), systemImage: "arrow.up.right.square")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassButtonStyle(height: 38))
                        .padding(.top, 4)
                    }
                }
                .padding(18)
                .frame(width: 260, alignment: .leading)
            }
        }
        .background(Color.white.opacity(0.05), in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1) }
    }

    /// The facts the site keeps, labelled. The site writes the values in Persian whatever the
    /// interface's language.
    private struct Fact: Hashable {
        let label: String
        let value: String
    }

    private var facts: [Fact] {
        guard let d = details else { return [] }
        return [
            d.fullName.flatMap { $0 == d.name ? nil : Fact(label: loc(.fullName), value: $0) },
            d.birthdate.map { Fact(label: loc(.born), value: $0) },
            d.deathdate.map { Fact(label: loc(.died), value: $0) },
            d.age.map { Fact(label: loc(.personAge), value: $0) },
            d.profession.map { Fact(label: loc(.profession), value: $0) },
        ].compactMap { $0 }
    }

    private func biography(_ paragraphs: [String]) -> some View {
        let long = paragraphs.joined().count > 1000
        let shown = wholeBiography || !long ? paragraphs : [String(paragraphs.joined(separator: "\n\n").prefix(800)) + "…"]
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, paragraph in
                    if profile == nil && SiteText.isHeading(paragraph) {
                        Text(paragraph).font(.app(17, .bold)).foregroundStyle(Theme.text1)
                    } else {
                        Text(paragraph).font(.app(16)).foregroundStyle(Theme.text2).lineSpacing(8)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: wholeBiography || !long ? 1 : 0.6),
                                       .init(color: .black.opacity(wholeBiography || !long ? 1 : 0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            if long {
                Button(wholeBiography ? loc(.readLess) : loc(.readMore)) {
                    withAnimation(.easeOut(duration: 0.25)) { wholeBiography.toggle() }
                }
                .buttonStyle(GlassButtonStyle(height: 34))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, (profile?.language ?? .fa).isRTL ? .rightToLeft : .leftToRight)
    }

    // MARK: Their titles

    @ViewBuilder
    private var footer: some View {
        if failed {
            SiteRetry(site: page > 0 || key == nil) {
                if page > 0 { await loadNext() } else { await loadProfile() }
            }
        } else if unidentified {
            Text(loc(.profileMissing)).foregroundStyle(Theme.text2)
        } else if key == nil && !canUseSite {
            HStack(spacing: 16) {
                Text(loc(app.inIran ? .siteOutOfReach : .profileKeyHint)).foregroundStyle(Theme.text2)
                if !app.inIran {
                    Button(loc(.settings)) { nav.go(.settings) }.buttonStyle(GlassButtonStyle(height: 34))
                }
            }
        } else if loading {
            ProgressView().controlSize(.regular).frame(maxWidth: .infinity).padding(.vertical, 20)
        } else if profile?.works.isEmpty == true || (posts.isEmpty && done) {
            Text(loc(.noMatches)).font(.app(16, .medium)).foregroundStyle(Theme.text2).frame(maxWidth: .infinity).padding(.vertical, 30)
        }
    }

    private func loadProfile() async {
        guard !loading, profile == nil, page == 0 else { return }
        if let key {
            loading = true
            failed = false
            do {
                let result = try await Filmography.shared.profile(for: person, lang: loc.lang, key: key,
                                                                  transport: APIClient.urlSessionTransport())
                guard !Task.isCancelled else { loading = false; return }
                profile = result
                unidentified = result == nil && !canUseSite
            } catch {
                failed = !Task.isCancelled && !canUseSite
            }
            loading = false
        }
        if profile == nil, canUseSite, !Task.isCancelled { await loadNext() }
    }

    private func search(_ work: PersonProfile.Work) async {
        let api = app.api
        defer { if selected?.id == work.id && !Task.isCancelled { selected = nil } }
        do {
            let result = try await Filmography.shared.lookup(work.item, lang: loc.lang, version: app.contentVersion) { query in
                try await api.get("search", ["query": query, "streamonly": APIClient.streamOnly(false), "page": "1"])
            }
            guard !Task.isCancelled, selected?.id == work.id, nav.opened.last == .person(person) else { return }
            switch result {
            case .open(let post): nav.open(post)
            case .choose(let results): choices = results
            case .missing: messages[work.id] = .workMissing
            }
        } catch {
            if !Task.isCancelled { messages[work.id] = .workSearchFailed }
        }
    }

    private func loadNext() async {
        guard !loading, page < pages else { return }
        loading = true
        failed = false
        defer { loading = false }
        do {
            let next: PostPage
            if let id = person.siteID {
                let result = try await app.api.site(SiteQuery.person(id: id, page: page + 1))
                guard let found = PersonDetails(site: result) else { throw APIError.server("person") }
                if details == nil { details = found }
                next = found.titles
            } else if let imdb = person.imdb {
                let q = SiteQuery.filmography(imdb: imdb, page: page + 1)
                next = PostPage(site: try await app.api.site(q.path, q.form))
            } else {
                return
            }
            guard !Task.isCancelled else { return }
            let known = Set(posts.map(\.id))
            posts += next.posts.filter { !known.contains($0.id) }
            page = next.page
            pages = next.pages
            done = true
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

private struct WorkCard: View {
    let work: PersonProfile.Work
    let busy: Bool
    let message: S?
    let action: () -> Void
    @Environment(\.loc) private var loc
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Mac.radius, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    Theme.surface2
                    Image(systemName: work.item.kind == .tv ? "tv" : "film")
                        .font(.system(size: 32)).foregroundStyle(Theme.text3)
                    RemoteImage(url: work.poster, maxPixel: Int(Mac.posterWidth * 1.5 * Display.scale))
                    if busy {
                        Color.black.opacity(0.45)
                        ProgressView().controlSize(.small)
                    }
                    if let message {
                        Text(loc(message)).font(.app(13, .medium)).foregroundStyle(.white)
                            .multilineTextAlignment(.center).padding(10)
                            .frame(maxWidth: .infinity).background(.black.opacity(0.85))
                    }
                }
                .frame(width: Mac.posterWidth, height: Mac.posterWidth * 1.5)
                .clipShape(shape)
                .overlay { shape.strokeBorder(hovering ? Theme.accent : Color.white.opacity(0.08), lineWidth: hovering ? 2 : 1) }
                Text(work.item.title).font(.app(14, .semibold)).foregroundStyle(Theme.text1)
                    .lineLimit(1).help(work.item.title)
                HStack(spacing: 6) {
                    if let year = work.item.year { Text(loc.num(year)) }
                    Text(loc(work.item.kind == .tv ? .series : .movie))
                }.font(.app(12)).foregroundStyle(Theme.text2)
            }
            .frame(width: Mac.posterWidth, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
