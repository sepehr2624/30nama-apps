import Foundation

enum TMDBRegion: String, CaseIterable {
    case canada = "CA", us = "US"
    var label: S { self == .canada ? .canada : .unitedStates }
    static let preference = "tmdbRegion"
}

/// Availability is for a specific TMDB title, independent of the 30nama stream.
struct WatchAvailability: Equatable {
    enum Offer: String, CaseIterable {
        case flatrate, free, ads, rent, buy

        var label: S {
            switch self {
            case .flatrate: return .watchSubscription
            case .free: return .free
            case .ads: return .watchAds
            case .rent: return .watchRent
            case .buy: return .watchBuy
            }
        }
    }

    struct Country: Equatable {
        let link: URL?
        var providers: [Offer: [String]] = [:]

        init(_ value: JSON) {
            if let url = value["link"].url, url.scheme == "https",
               url.host == "www.themoviedb.org", url.user == nil, url.password == nil,
               url.port == nil, url.path.hasSuffix("/watch") {
                link = url
            } else {
                link = nil
            }
            for offer in Offer.allCases {
                var seen = Set<String>()
                let names = value[offer.rawValue].array.compactMap { item -> String? in
                    guard case .string = item["provider_name"], let name = item["provider_name"].text,
                          seen.insert(name.lowercased()).inserted else { return nil }
                    return name
                }
                if !names.isEmpty { providers[offer] = names }
            }
        }
    }

    private let results: JSON

    init?(_ json: JSON) {
        guard let countries = json["results"].object else { return nil }
        results = .object(countries.filter { TMDBRegion(rawValue: $0.key) != nil })
    }

    subscript(region: TMDBRegion) -> Country { Country(results[region.rawValue]) }

    /// One request covers both regions. Never persist the request URL or credentials.
    static func load(id: Int, isSeries: Bool, key: String?, folder: URL, transport: Transport,
                     now: Date = Date()) async -> WatchAvailability? {
        guard id > 0, let key, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let kind = isSeries ? "tv" : "movie"
        let file = folder.appendingPathComponent("providers-\(kind)-\(id).json")
        if let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           (0..<(24 * 3600)).contains(now.timeIntervalSince(date)),
           let data = try? Data(contentsOf: file), let json = try? JSON.parse(data),
           let saved = WatchAvailability(json) { return saved }
        let request = TMDB.request("\(kind)/\(id)/watch/providers", key: key)
        guard let (data, response) = try? await transport(request), response.statusCode == 200,
              !Task.isCancelled, let json = try? JSON.parse(data), json["id"].int == id,
              let fresh = WatchAvailability(json) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSON.object(["results": fresh.results]).data()?.write(to: file, options: .atomic)
        return fresh
    }
}
