import Foundation

enum ResourceMode: String, CaseIterable {
    case automatic, batterySaver, balanced, performance

    var label: S {
        switch self {
        case .automatic: .resourceAuto
        case .batterySaver: .batterySaver
        case .balanced: .balanced
        case .performance: .highPerformance
        }
    }
}

/// Limits for optional work only. The movie's decoder and quality are independent.
struct ResourcePolicy: Equatable {
    enum Pressure { case normal, warning, critical }
    let artworkMiB: Int
    let previewFrames: Int
    let allowsBackgroundVideo: Bool
    let allowsMotion: Bool
    let parallelDownloads: Int
    private let connections: Int

    init(memoryBytes: UInt64, mode: ResourceMode = .automatic, onBattery: Bool = false,
         batteryPercent: Int? = nil, lowPower: Bool = false, hot: Bool = false,
         pressure: Pressure = .normal) {
        // Round down on intermediate configurations, including 12, 18 and 36 GiB.
        let gibibytes = Int(memoryBytes / 1_073_741_824)
        let tier = max(1, min(4, gibibytes / 8))
        let constrained = hot || pressure != .normal || lowPower || (onBattery && (batteryPercent ?? 100) <= 20)
        let saving = constrained || mode == .batterySaver
        let mobile = mode == .automatic && onBattery
        let balanced = mode == .balanced || mobile
        let budget = tier * 64
        if pressure == .critical {
            artworkMiB = 16
        } else if saving {
            artworkMiB = min(64, budget / 2)
        } else if balanced {
            artworkMiB = min(128, budget)
        } else {
            artworkMiB = budget
        }
        allowsMotion = !saving && !mobile
        allowsBackgroundVideo = !saving && !balanced
        previewFrames = saving ? 0 : min(balanced ? 12 : 40, tier * 12)
        parallelDownloads = saving || mobile ? 1 : min(balanced ? 2 : 3, tier)
        // Ranges write straight to disk. Pressure and power, not installed RAM, constrain them.
        connections = saving ? 1 : (balanced ? 2 : 4)
    }

    /// Zero means automatic. Keep an existing manual choice intact.
    func downloadLimit(manual: Int, playing: Bool) -> Int {
        if manual > 0 { return manual }
        return playing ? 1 : parallelDownloads
    }

    func connectionLimit(playing: Bool) -> Int {
        playing ? 1 : connections
    }
}
