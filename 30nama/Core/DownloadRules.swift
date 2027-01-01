import Foundation

/// Asking for a file next never interrupts one already running.
struct DownloadOrder: Comparable {
    let added: Date
    let promoted: Date?

    static func < (lhs: Self, rhs: Self) -> Bool {
        switch (lhs.promoted, rhs.promoted) {
        case (let a?, let b?) where a != b: return a > b
        case (_?, nil): return true
        case (nil, _?): return false
        default: return lhs.added < rhs.added
        }
    }
}

/// Sample the existing progress callbacks. A resumed file starts a new measurement.
struct DownloadRate {
    private var sample: (bytes: Int64, time: TimeInterval)?
    private(set) var bytesPerSecond: Double = 0

    mutating func record(_ bytes: Int64, at time: TimeInterval) {
        guard let last = sample, bytes >= last.bytes, time >= last.time else {
            sample = (bytes, time)
            bytesPerSecond = 0
            return
        }
        let elapsed = time - last.time
        guard elapsed >= 1 else { return }
        let rate = Double(bytes - last.bytes) / elapsed
        bytesPerSecond = bytesPerSecond == 0 ? rate : bytesPerSecond * 0.7 + rate * 0.3
        sample = (bytes, time)
    }

    func remaining(received: Int64, expected: Int64) -> TimeInterval? {
        guard expected > received, expected < Int64.max, bytesPerSecond > 0 else { return nil }
        let seconds = Double(expected - received) / bytesPerSecond
        return seconds < 365 * 86_400 ? seconds.rounded(.up) : nil
    }
}

/// When a download that failed is worth trying again, and how long to wait first. A dropped
/// connection, a busy server or a time-out are passing; a refusal (an expired link, a missing
/// file) is not. Waits double from two seconds, with a little jitter, and a server's own
/// Retry-After is honoured. The schedule is after the Tachyon download manager's (MIT).
enum RetryPolicy {
    static let attempts = 6
    private static let longest: TimeInterval = 120

    /// Whether an answer with this status may come right on a later try.
    static func passing(_ status: Int?) -> Bool {
        guard let status else { return true }
        return status == 408 || status == 429 || status >= 500
    }

    /// The wait before try number `attempt` + 1, or nil to give up.
    /// - Parameters:
    ///   - attempt: Tries made so far, from 1.
    ///   - status: The HTTP status that ended the last try; nil for a dropped connection or a time-out.
    static func next(attempt: Int, status: Int?, retryAfter: TimeInterval? = nil, jitter: Double = 0.5) -> TimeInterval? {
        guard attempt < attempts, passing(status) else { return nil }
        if let asked = retryAfter, asked > 0 { return min(asked, longest) }
        let seconds = min(longest, 2 * pow(2, Double(attempt - 1)))
        return seconds * (0.75 + 0.5 * min(1, max(0, jitter)))
    }
}

/// The hours of the day downloads may run in, for a line that is cheaper or freer at night. From
/// 30nama's own desktop app. `from` to `to` in whole hours of local time, and across midnight
/// when `from` is the later one: 2 to 8 is the early morning, 23 to 7 the night.
enum DownloadHours {
    /// A single wake-up at the next local boundary, including nights across a clock change.
    static func nextChange(from: Int?, to: Int?, after date: Date, calendar: Calendar = .current) -> Date? {
        guard let from, let to, from != to else { return nil }
        let hour = open(from: from, to: to, at: date, calendar: calendar) ? to : from
        return calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: 0, second: 0),
                                 matchingPolicy: .nextTime)
    }

    /// Whether downloads may run at `date`. No hours set, or the same hour twice, is any time.
    static func open(from: Int?, to: Int?, at date: Date, calendar: Calendar = .current) -> Bool {
        guard let start = from, let end = to, start != end else { return true }
        let hour = calendar.component(.hour, from: date)
        return start < end ? hour >= start && hour < end : hour >= start || hour < end
    }
}

/// A cap on how fast downloads come in, shared by every connection: a bucket that fills at the
/// allowed rate and holds at most a second's worth. Each piece that arrives is taken from it, and
/// a connection that has overdrawn it waits until it is back to zero.
final class RateLimit: @unchecked Sendable {
    private let lock = NSLock()
    private var allowance: Double = 0
    private var last: TimeInterval?
    private var rate: Double = 0

    /// Bytes a second; zero or less is no limit.
    var bytesPerSecond: Double {
        get { lock.withLock { rate } }
        set { lock.withLock { rate = newValue; allowance = min(allowance, max(0, newValue)) } }
    }

    /// Takes `bytes` from the budget at time `now` and says how long to wait before reading more.
    func take(_ bytes: Int, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        lock.withLock {
            guard rate > 0 else { return 0 }
            if let last { allowance = min(rate, allowance + (now - last) * rate) }
            last = now
            allowance -= Double(bytes)
            return allowance >= 0 ? 0 : -allowance / rate
        }
    }
}

/// Ranges must refer to the same representation before any bytes go into the partial file.
struct DownloadRange: Equatable {
    let first: Int64
    let last: Int64
    let total: Int64

    init?(_ header: String?) {
        guard let header, header.lowercased().hasPrefix("bytes ") else { return nil }
        let parts = header.dropFirst(6).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let total = Int64(parts[1]) else { return nil }
        let limits = parts[0].split(separator: "-", omittingEmptySubsequences: false)
        guard limits.count == 2, let first = Int64(limits[0]), let last = Int64(limits[1]),
              first >= 0, first <= last, last < total else { return nil }
        self.first = first
        self.last = last
        self.total = total
    }

    static func validator(_ response: HTTPURLResponse) -> String? {
        if let tag = response.value(forHTTPHeaderField: "ETag"), tag.hasPrefix("\""), tag.hasSuffix("\"") {
            return tag
        }
        return response.value(forHTTPHeaderField: "Last-Modified")
    }
}
