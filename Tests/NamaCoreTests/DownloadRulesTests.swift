import XCTest
@testable import NamaCore

final class DownloadRulesTests: XCTestCase {
    func testRangesAndValidators() throws {
        let range = try XCTUnwrap(DownloadRange("bytes 256-1023/1024"))
        XCTAssertEqual(range.first, 256)
        XCTAssertEqual(range.last, 1023)
        XCTAssertEqual(range.total, 1024)
        for value in ["bytes */1024", "bytes 5-3/10", "bytes 0-10/10", "bits 0-0/10", "bytes 0-0/*", ""] {
            XCTAssertNil(DownloadRange(value))
        }
        func validator(_ tag: String) -> String? {
            let url = URL(string: "https://example.com/file")!
            let response = HTTPURLResponse(url: url, statusCode: 206, httpVersion: nil,
                                           headerFields: ["ETag": tag, "Last-Modified": "Wed, 08 Jan 2025 12:00:00 GMT"])!
            return DownloadRange.validator(response)
        }
        XCTAssertEqual(validator(#""version""#), #""version""#)
        XCTAssertEqual(validator(#"W/"weak""#), "Wed, 08 Jan 2025 12:00:00 GMT")
    }

    func testPromotionsDoNotReorderOrdinaryEpisodes() {
        let date = Date(timeIntervalSince1970: 1_000)
        let first = DownloadOrder(added: date, promoted: nil)
        let second = DownloadOrder(added: date.addingTimeInterval(1), promoted: nil)
        let earlier = DownloadOrder(added: date, promoted: date)
        let latest = DownloadOrder(added: date, promoted: date.addingTimeInterval(1))
        XCTAssertEqual([second, earlier, latest, first].sorted(), [latest, earlier, first, second])
    }

    func testDownloadRateIgnoresSavedBytesAndUnknownSizes() {
        var rate = DownloadRate()
        rate.record(500, at: 0)
        rate.record(550, at: 0.5)
        XCTAssertNil(rate.remaining(received: 550, expected: 1000))
        rate.record(600, at: 1)
        XCTAssertEqual(rate.bytesPerSecond, 100)
        XCTAssertEqual(rate.remaining(received: 600, expected: 1001), 5)
        XCTAssertNil(rate.remaining(received: 600, expected: 0))
        XCTAssertNil(rate.remaining(received: 600, expected: .max))
        rate.record(800, at: 2)
        XCTAssertEqual(rate.bytesPerSecond, 130)
        rate.record(0, at: 3)
        XCTAssertEqual(rate.bytesPerSecond, 0)
    }

    func testScheduleOnlyWakesAtBoundaries() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        let before = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 22)))
        func next(_ from: Int?, _ to: Int?, _ date: Date) -> Date? {
            DownloadHours.nextChange(from: from, to: to, after: date, calendar: calendar)
        }
        XCTAssertNil(next(nil, 7, before))
        XCTAssertNil(next(7, 7, before))
        let start = try XCTUnwrap(next(23, 7, before))
        XCTAssertEqual(start.timeIntervalSince(before), 3600)
        let end = try XCTUnwrap(next(23, 7, start))
        XCTAssertEqual(calendar.component(.hour, from: end), 7)
        XCTAssertEqual(end.timeIntervalSince(start), 7 * 3600, "spring forward")
        XCTAssertEqual(next(7, 17, start), end)
        XCTAssertEqual(calendar.component(.hour, from: try XCTUnwrap(next(2, 8, start))), 3)
    }

    func testWaitsLongerEachTime() {
        XCTAssertEqual(RetryPolicy.next(attempt: 1, status: nil), 2)
        XCTAssertEqual(RetryPolicy.next(attempt: 2, status: 503), 4)
        XCTAssertEqual(RetryPolicy.next(attempt: 4, status: nil), 16)
        XCTAssertEqual(RetryPolicy.next(attempt: 1, status: nil, jitter: 0), 1.5, "a little either way, so many downloads do not knock at once")
        XCTAssertNil(RetryPolicy.next(attempt: RetryPolicy.attempts, status: nil), "and then gives up")
    }

    func testARefusalIsNotTriedAgain() {
        XCTAssertNil(RetryPolicy.next(attempt: 1, status: 403), "an expired link")
        XCTAssertNil(RetryPolicy.next(attempt: 1, status: 404))
        XCTAssertNotNil(RetryPolicy.next(attempt: 1, status: 429))
        XCTAssertNotNil(RetryPolicy.next(attempt: 1, status: 408))
    }

    func testHonoursTheServersOwnWait() {
        XCTAssertEqual(RetryPolicy.next(attempt: 1, status: 429, retryAfter: 30), 30)
        XCTAssertEqual(RetryPolicy.next(attempt: 1, status: 503, retryAfter: 3600), 120, "within reason")
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 17, hour: hour, minute: minute))!
    }

    func testAnyTimeWithoutHours() {
        XCTAssertTrue(DownloadHours.open(from: nil, to: nil, at: at(15)))
        XCTAssertTrue(DownloadHours.open(from: 3, to: 3, at: at(15)), "the same hour twice is no limit")
    }

    func testWithinTheDay() {
        XCTAssertFalse(DownloadHours.open(from: 2, to: 8, at: at(1, 59)))
        XCTAssertTrue(DownloadHours.open(from: 2, to: 8, at: at(2)))
        XCTAssertTrue(DownloadHours.open(from: 2, to: 8, at: at(7, 59)))
        XCTAssertFalse(DownloadHours.open(from: 2, to: 8, at: at(8)), "up to the hour, not through it")
    }

    func testAcrossMidnight() {
        XCTAssertTrue(DownloadHours.open(from: 23, to: 7, at: at(23, 30)))
        XCTAssertTrue(DownloadHours.open(from: 23, to: 7, at: at(0)))
        XCTAssertTrue(DownloadHours.open(from: 23, to: 7, at: at(6, 59)))
        XCTAssertFalse(DownloadHours.open(from: 23, to: 7, at: at(7)))
        XCTAssertFalse(DownloadHours.open(from: 23, to: 7, at: at(12)))
    }

    func testRateLimitKeepsToTheRate() {
        let limit = RateLimit()
        XCTAssertEqual(limit.take(10_000_000, now: 0), 0, "no limit set")
        limit.bytesPerSecond = 1000
        XCTAssertEqual(limit.take(500, now: 10), 0.5, accuracy: 0.001, "an empty bucket: half a second for half a second's worth")
        XCTAssertEqual(limit.take(500, now: 11), 0, accuracy: 0.001, "a second later the debt is paid, and this piece with it")
        XCTAssertEqual(limit.take(3000, now: 100), 2, accuracy: 0.001, "a long rest saves at most a second's worth")
    }
}
