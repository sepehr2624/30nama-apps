import XCTest
@testable import NamaCore

final class CatalogFilterTests: XCTestCase {
    private func item(_ id: Int, _ status: String, kind: String = "series") -> [String: Any] {
        ["id": id, "options": ["title_type": kind, "is_series": kind != "movie"] as [String: Any],
         "air": ["air_status": status]]
    }

    private func page(_ number: Int, _ items: [[String: Any]]) -> PostPage {
        PostPage(JSON(["posts": items, "page": number, "pages": 3, "total": 6] as [String: Any]))
    }

    func testStatusInBothCatalogueLanguages() {
        for (english, persian, expected) in [("Continuing", "در حال پخش", AirStatus.airing),
                                              ("Season End", "پایان فصل", .betweenSeasons),
                                              ("Ended", "تمام شده", .ended)] {
            XCTAssertEqual(AirStatus(catalogueValue: english), expected)
            XCTAssertEqual(AirStatus(catalogueValue: persian), expected)
        }
        for value in [nil, "", "Canceled", "کنسل شده", "Returning"] {
            XCTAssertNil(AirStatus(catalogueValue: value))
        }
    }

    func testSearchCombinesKindAndStatus() {
        let results = page(1, [item(1, "Ended", kind: "movie"), item(2, "Ended", kind: "anime"),
                               item(3, "Season End"), item(4, "Ended"), item(5, "")])
        XCTAssertEqual(results.posts.filter(CatalogFilter().includes).count, 5)
        XCTAssertEqual(results.posts.filter(CatalogFilter(kind: .movie).includes).map(\.id), [1])
        XCTAssertEqual(results.posts.filter(CatalogFilter(status: .ended).includes).map(\.id), [2, 4])
        XCTAssertEqual(results.posts.filter(CatalogFilter(kind: .series, status: .ended).includes).map(\.id), [4])
        XCTAssertEqual(results.posts.filter(CatalogFilter(kind: .anime, status: .ended).includes).map(\.id), [2])
    }

    func testSparsePagesAndCounts() {
        var pages = CatalogPages(filter: CatalogFilter(status: .ended))
        pages.append(page(1, [item(1, "Continuing"), item(2, "Season End")]))
        XCTAssertEqual(pages.nextPage, 2)
        XCTAssertTrue(pages.posts.isEmpty)
        XCTAssertNil(pages.total)
        pages.append(page(2, [item(3, "Ended"), item(4, "")]))
        XCTAssertNil(pages.total)
        pages.append(page(3, [item(3, "Ended"), item(5, "تمام شده")]))
        XCTAssertEqual(pages.posts.map(\.id), [3, 5])
        XCTAssertEqual(pages.total, 2)
        XCTAssertNil(pages.nextPage)
    }

    func testUnfilteredPagingAndRepeatedResponse() {
        var pages = CatalogPages()
        let first = page(1, [item(1, ""), item(2, "Canceled")])
        pages.append(first)
        XCTAssertEqual(pages.total, 6)
        pages.append(first)
        XCTAssertEqual(pages.posts.map(\.id), [1, 2])
        XCTAssertNil(pages.nextPage)
    }

    func testMiniseriesUsesTheServiceTypeWithOtherFilters() {
        let query = AdvancedQuery(genres: ["drama"], type: "miniseries", score: "7")
        XCTAssertEqual(query.parameters(), #"{"genre":["drama"],"imdb_rate":7,"stream":"true","type":["miniseries"]}"#)
    }
}
