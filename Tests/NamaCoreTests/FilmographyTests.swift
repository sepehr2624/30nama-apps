import XCTest
@testable import NamaCore

final class FilmographyTests: XCTestCase {
    private static let sample = """
    {"id":42,"name":"Sample","biography":"English text",
     "translations":{"translations":[{"iso_639_1":"fa","data":{"biography":"متن فارسی"}}]},
     "combined_credits":{"cast":[
        {"id":2,"media_type":"movie","title":"Autumn","release_date":"2020-10-01"},
        {"id":1,"media_type":"tv","name":"Next","first_air_date":"2023-01-03"},
        {"id":3,"media_type":"movie","title":"Unknown"},
        {"id":5,"media_type":"movie","title":"Skip","adult":true}],
     "crew":[{"id":1,"media_type":"movie","title":"Spring","release_date":"2020-03-01"},
             {"id":2,"media_type":"movie","title":"Autumn","release_date":"2020-10-01"}]}}
    """

    func testDatesDuplicatesAndLanguages() throws {
        let json = try JSON.parse(Data(Self.sample.utf8))
        let profile = try XCTUnwrap(PersonProfile(json, lang: .fa))
        XCTAssertEqual(profile.works.map(\.id), ["tv1", "movie2", "movie1", "movie3"])
        XCTAssertEqual(profile.biography, ["متن فارسی"])
        XCTAssertEqual(profile.language, .fa)
        let fallback = try XCTUnwrap(PersonProfile(json, lang: .ar))
        XCTAssertEqual(fallback.biography, ["English text"])
        XCTAssertEqual(fallback.language, .en)
        XCTAssertNil(PersonProfile(JSON(["name":"Incomplete"]), lang: .en))
    }

    func testExistingTitleSuppliesActorAndDirectorIDs() throws {
        let data = #"{"credits":{"cast":[{"name":"Actor","id":3}],"crew":[{"name":"Director","job":"Director","id":7}]}}"#
        let info = TMDB.info(in: try JSON.parse(Data(data.utf8)), lang: .en)
        XCTAssertEqual(info.castIDs["actor"], 3)
        XCTAssertEqual(info.crew.first?.id, 7)
    }

    func testIMDbAndCombinedRequestThenReuse() async throws {
        let service = Filmography()
        let actor = Person(name: "Sample", imdb: "nm1234567")
        let profile = try await service.profile(for: actor, lang: .fa, key: "fixture") { request in
            let url = try XCTUnwrap(request.url)
            let data: String
            if url.path == "/3/find/nm1234567" {
                data = #"{"person_results":[{"id":42}]}"#
            } else {
                XCTAssertEqual(url.path, "/3/person/42")
                XCTAssertTrue(url.query?.contains("combined_credits") == true)
                XCTAssertTrue(url.query?.contains("translations") == true)
                data = Self.sample
            }
            return (Data(data.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertEqual(profile?.works.count, 4)
        let cached = try await service.profile(for: actor, lang: .fa, key: "fixture") { _ in
            XCTFail("Profile requested twice")
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertEqual(cached?.biography, profile?.biography)
    }

    func testNamesakesDoNotPickTheFirstPerson() async throws {
        let result = try await Filmography().profile(for: Person(name: "Sam"), lang: .en, key: "fixture") { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.path, "/3/search/person")
            let data = #"{"results":[{"name":"Sam","id":1},{"name":"Sam","id":2}]}"#
            return (Data(data.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertNil(result)
    }

    func testSearchFailureRetryAndAmbiguity() async throws {
        let service = Filmography()
        let item = try XCTUnwrap(TMDBItem(JSON(["id":1,"title":"Spring","release_date":"2020-03-01"] as [String:Any])))
        do {
            _ = try await service.lookup(item, lang: .fa, version: 0) { _ in throw URLError(.timedOut) }
            XCTFail("Network error treated as a miss")
        } catch { XCTAssertEqual((error as? URLError)?.code, .timedOut) }
        let found = try await service.lookup(item, lang: .fa, version: 0) { query in
            XCTAssertEqual(query, "Spring")
            return try JSON.parse(Data(#"{"posts":[{"post":{"id":4,"title":{"english":"Spring 2020"},"info":{"year":2020}}}]}"#.utf8))
        }
        guard case .open(let post) = found else { return XCTFail("Missing unique match") }
        XCTAssertEqual(post.id, 4)
        _ = try await service.lookup(item, lang: .fa, version: 0) { _ in
            XCTFail("Unnecessary second search")
            return .null
        }
        let namesakes = try await service.lookup(item, lang: .fa, version: 1) { _ in
            try JSON.parse(Data(#"{"posts":[{"id":1,"title":{"english":"Spring 2018"}},{"id":2,"title":{"english":"Spring 2020"}}]}"#.utf8))
        }
        guard case .choose(let choices) = namesakes else { return XCTFail("Expected a choice") }
        XCTAssertEqual(choices.count, 2)
        let absent = try await service.lookup(item, lang: .en, version: 1) { _ in JSON(["posts":[]]) }
        guard case .missing = absent else { return XCTFail("Expected empty results") }
    }
}
