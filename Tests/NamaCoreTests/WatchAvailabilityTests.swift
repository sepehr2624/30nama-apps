import XCTest
@testable import NamaCore

final class WatchAvailabilityTests: XCTestCase {
    func testRegionalListsKeepWeeklyTrendsGlobal() {
        for region in TMDBRegion.allCases {
            let movies = TrendingRow.pop.sources(region: region)
            XCTAssertEqual(movies.map(\.path), ["/movie/now_playing", "/discover/movie"])
            XCTAssertEqual(movies[0].params["region"], region.rawValue)
            let series = TrendingRow.fresh.sources(region: region)
            XCTAssertEqual(series.count, 3)
            for source in series + [movies[1]] {
                XCTAssertEqual(source.params["watch_region"], region.rawValue)
                XCTAssertEqual(source.params["with_watch_monetization_types"], "flatrate|free|ads|rent|buy")
            }
            XCTAssertEqual(TrendingRow.trend.sources(region: region).first?.params, ["language": "en-US"])
        }
        XCTAssertEqual(TrendingRow.pop.sources().last?.path, "/trending/movie/day")
    }

    func testRegionsHaveDistinctListCaches() async {
        let seen = Recorder()
        let client = Trending(key: "test", transport: { request in
            let url = try XCTUnwrap(request.url)
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            seen.add(items.first { ["region", "watch_region"].contains($0.name) }?.value ?? "")
            return (Data(#"{"results":[]}"#.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }, search: { _ in XCTFail("Unexpected search"); return .null })
        for country in [TMDBRegion.canada, .us, .canada] { _ = await client.row(.pop, region: country) }
        XCTAssertEqual(seen.values, ["CA", "CA", "US", "US"])
    }

    func testOffersKeptSeparateAndDuplicatesRemoved() throws {
        let data = Data(#"""
        {"results":{
          "CA":{"flatrate":[{"provider_name":"One"},{"provider_name":" one "},{"provider_name":null},{}],
                "rent":[{"provider_name":"One"}],"link":"https://www.themoviedb.org/movie/42/watch?locale=CA"},
          "US":{"ads":[{"provider_name":"Two"}],"free":[{"provider_name":"Three"}],
                "buy":[{"provider_name":"Four"}],"link":"https://www.themoviedb.org.example.org/movie/42/watch"}
        }}
        """#.utf8)
        let result = try XCTUnwrap(WatchAvailability(JSON.parse(data)))
        XCTAssertEqual(result[.canada].providers, [.flatrate: ["One"], .rent: ["One"]])
        XCTAssertEqual(result[.canada].link?.query, "locale=CA")
        XCTAssertEqual(result[.us].providers, [.ads: ["Two"], .free: ["Three"], .buy: ["Four"]])
        XCTAssertNil(result[.us].link)
    }

    func testUnknownCountryAndInvalidResponseAreDifferent() throws {
        XCTAssertNil(WatchAvailability(JSON(["success": false])))
        let empty = try XCTUnwrap(WatchAvailability(JSON(["results": ["US": ["free": [["provider_name": "Example"]]]]])))
        XCTAssertTrue(empty[.canada].providers.isEmpty)
        XCTAssertEqual(TMDB.info(in: JSON(["id": "42"]), lang: .fa).tmdbID, 42)
    }

    func testCacheIsPerMediaTypeExpiresAndContainsNoKey() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let seen = Recorder()
        let network: Transport = { request in
            let url = try XCTUnwrap(request.url)
            seen.add(url.path)
            let data = Data(#"{"id":42,"results":{"CA":{"free":[{"provider_name":"One"}]},"UK":{"other":"unused"}}}"#.utf8)
            return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        for series in [false, false, true] {
            let result = await WatchAvailability.load(id: 42, isSeries: series, key: "secret-test-key", folder: folder, transport: network)
            XCTAssertEqual(result?[.canada].providers[.free], ["One"])
        }
        _ = await WatchAvailability.load(id: 42, isSeries: false, key: "secret-test-key", folder: folder,
                                         transport: network, now: Date().addingTimeInterval(86500))
        XCTAssertEqual(seen.values, ["/3/movie/42/watch/providers", "/3/tv/42/watch/providers", "/3/movie/42/watch/providers"])
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let data = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(data.contains("secret-test-key"))
            XCTAssertFalse(data.contains("unused"))
        }
    }

    func testMissingKeySkipsNetworkAndErrorsAreNotCached() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let seen = Recorder()
        for key in [nil, " ", "invalid", "invalid"] {
            let result = await WatchAvailability.load(id: 1, isSeries: false, key: key, folder: folder) { request in
                let url = try XCTUnwrap(request.url)
                seen.add(url.path)
                return (Data(), HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)!)
            }
            XCTAssertNil(result)
        }
        XCTAssertEqual(seen.values.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }
}
