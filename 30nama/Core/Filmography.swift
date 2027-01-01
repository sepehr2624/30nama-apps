import Foundation

struct PersonProfile {
    struct Work: Identifiable {
        let item: TMDBItem
        let date: String?
        let poster: URL?
        var id: String { item.key }

        init?(_ entry: JSON) {
            guard !entry["adult"].bool, ["tv", "movie"].contains(entry["media_type"].text),
                  let item = TMDBItem(entry), item.id > 0, !item.title.isEmpty else { return nil }
            self.item = item
            date = entry[item.kind == .movie ? "release_date" : "first_air_date"].text
            poster = entry["poster_path"].text.flatMap { URL(string: TMDB.images + "w342" + $0) }
        }
    }

    let name: String
    let photo: URL?
    let biography: [String]
    let language: Lang
    let works: [Work]

    init?(_ json: JSON, lang: Lang) {
        let credits = json["combined_credits"]
        guard let name = json["name"].text, case .array = credits["cast"], case .array = credits["crew"] else { return nil }
        self.name = name
        photo = json["profile_path"].text.flatMap { URL(string: TMDB.images + "h632" + $0) }
        let translated = json["translations"]["translations"].array.first {
            $0["iso_639_1"].text == lang.rawValue && $0["data"]["biography"].text != nil
        }?["data"]["biography"].text
        language = translated == nil ? .en : lang
        biography = (translated ?? json["biography"].text ?? "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var seen = Set<String>()
        works = (credits["cast"].array + credits["crew"].array).compactMap(Work.init)
            .filter { seen.insert($0.id).inserted }
            .sorted {
                if $0.date != $1.date { return ($0.date ?? "") > ($1.date ?? "") }
                return $0.item.title.localizedCaseInsensitiveCompare($1.item.title) == .orderedAscending
            }
    }
}

/// Cache only parsed metadata and archive results, never request URLs or service keys.
actor Filmography {
    static let shared = Filmography()
    private struct ProfileKey: Hashable {
        let person: Person
        let lang: Lang
    }
    private var profiles: [ProfileKey: (Date, PersonProfile)] = [:]
    private var matches: [String: (Date, Match)] = [:]

    func profile(for person: Person, lang: Lang, key: String, transport: Transport) async throws -> PersonProfile? {
        let cacheKey = ProfileKey(person: person, lang: lang)
        if let (date, value) = profiles[cacheKey], -date.timeIntervalSinceNow < 86400 { return value }
        func fetch(_ request: URLRequest) async throws -> JSON {
            try Task.checkCancellation()
            let (data, response) = try await transport(request)
            try Task.checkCancellation()
            guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
            return try JSON.parse(data)
        }

        var id = person.tmdbID
        if id == nil, let imdb = person.imdb, let range = imdb.range(of: #"nm[0-9]{6,10}"#, options: .regularExpression) {
            let result = try await fetch(TMDB.findRequest(imdbID: String(imdb[range]), key: key))
            id = result["person_results"][0]["id"].int
        }
        if id == nil {
            let found = try await fetch(TMDB.request("search/person", query: [
                .init(name: "query", value: person.name), .init(name: "include_adult", value: "false")
            ], key: key))
            // Do not guess between people who share a name.
            let exact = found["results"].array.filter {
                [$0["name"].text, $0["original_name"].text].compactMap { $0 }.contains {
                    $0.compare(person.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                }
            }
            guard exact.count == 1 else { return nil }
            id = exact[0]["id"].int
        }
        guard let id, id > 0 else { return nil }
        let extra = lang == .en ? "combined_credits" : "combined_credits,translations"
        let json = try await fetch(TMDB.request("person/\(id)", query: [
            .init(name: "language", value: "en-US"), .init(name: "append_to_response", value: extra)
        ], key: key))
        guard json["id"].int == id, let value = PersonProfile(json, lang: lang) else { throw URLError(.cannotParseResponse) }
        if profiles.count >= 24, let oldest = profiles.min(by: { $0.value.0 < $1.value.0 }) { profiles[oldest.key] = nil }
        profiles[cacheKey] = (Date(), value)
        return value
    }

    enum Match {
        case open(Post)
        case choose([Post])
        case missing
    }

    func lookup(_ item: TMDBItem, lang: Lang, version: Int, search: Trending.Search) async throws -> Match {
        let key = "\(version).\(lang.rawValue).\(item.key)"
        if let (date, value) = matches[key], -date.timeIntervalSinceNow < 900 { return value }
        let result = try await find(item, search: search)
        try Task.checkCancellation()
        if matches.count >= 64, let oldest = matches.min(by: { $0.value.0 < $1.value.0 }) { matches[oldest.key] = nil }
        matches[key] = (Date(), result)
        return result
    }

    private func find(_ item: TMDBItem, search: Trending.Search) async throws -> Match {
        let names = [item.title, item.originalTitle].compactMap { $0 }
        for query in TitleMatch.queries(for: item) {
            try Task.checkCancellation()
            let response = try await search(query)
            try Task.checkCancellation()
            var seen = Set<Int>()
            let candidates = Post.list(response).filter { post in
                guard post.isSeries == (item.kind == .tv), seen.insert(post.id).inserted else { return false }
                return [post.titleEnglish, post.titleLocal].compactMap { $0 }.contains { title in
                    names.contains {
                        TitleMatch.similarity(TitleMatch.stripYear(title), $0) >= 0.8 ||
                        TitleMatch.similarity(title, $0) >= 0.8 || title == $0
                    }
                }
            }
            if candidates.count == 1, let only = candidates.first, let year = item.year, only.year == year,
               let title = only.titleEnglish, names.contains(where: {
                   TitleMatch.similarity(title, $0) == 1 || TitleMatch.similarity(TitleMatch.stripYear(title), $0) == 1
               }) { return .open(only) }
            if !candidates.isEmpty { return .choose(candidates) }
        }
        return .missing
    }
}
