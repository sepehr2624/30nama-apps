import SwiftUI

enum SubtitleFont: String, CaseIterable {
    case vazirmatn = "Vazirmatn"
    case system
    case tahoma = "Tahoma"
    case arial = "Arial"
    case georgia = "Georgia"

    func font(size: CGFloat) -> Font {
        switch self {
        case .vazirmatn: return .app(size, .semibold)
        case .system: return .system(size: size, weight: .semibold)
        default: return .custom(rawValue, fixedSize: size)
        }
    }
}

/// Shared by the settings preview and both video backends.
struct SubtitleText: View {
    let lines: SubtitleLines
    let englishFirst: Bool
    let height: CGFloat
    @Environment(AppModel.self) private var app
    @AppStorage("subtitle.fa.font") private var persianFont = SubtitleFont.vazirmatn
    @AppStorage("subtitle.en.font") private var englishFont = SubtitleFont.vazirmatn
    @AppStorage("subtitle.fa.size") private var persianSize = 0
    @AppStorage("subtitle.en.size") private var englishSize = 0

    var body: some View {
        VStack(spacing: 0) {
            if englishFirst { english }
            if !lines.persian.isEmpty {
                Text(verbatim: lines.persian)
                    .font(persianFont.font(size: scaled(persianSize)))
                    .environment(\.layoutDirection, .rightToLeft)
            }
            if !englishFirst { english }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Color(nsColor: app.settings.subtitleColor.color))
    }

    @ViewBuilder private var english: some View {
        if !lines.english.isEmpty {
            Text(verbatim: lines.english)
                .font(englishFont.font(size: scaled(englishSize)))
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func scaled(_ value: Int) -> CGFloat {
        max(15, CGFloat(value == 0 ? app.settings.subtitleSize : value) * height / 1080)
    }
}
