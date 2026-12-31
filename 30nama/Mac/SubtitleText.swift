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
    private var style = SubtitlePreferences()

    var body: some View {
        VStack(spacing: 0) {
            if englishFirst { english }
            if !lines.persian.isEmpty {
                Text(verbatim: lines.persian)
                    .font(style.persianFont.font(size: style.size(.persian, height: height)))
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
                .font(style.englishFont.font(size: style.size(.english, height: height)))
                .environment(\.layoutDirection, .leftToRight)
        }
    }
}

@MainActor
struct SubtitlePreferences: DynamicProperty {
    @Environment(AppModel.self) private var app
    @AppStorage("subtitle.fa.font") var persianFont = SubtitleFont.vazirmatn
    @AppStorage("subtitle.en.font") var englishFont = SubtitleFont.vazirmatn
    @AppStorage("subtitle.fa.size") private var persianSize = 0
    @AppStorage("subtitle.en.size") private var englishSize = 0

    @AppStorage("subtitle.fa.percent") private var persianPercent: Int?
    @AppStorage("subtitle.en.percent") private var englishPercent: Int?

    func percent(_ language: SubtitleMode) -> Int {
        let english = language == .english
        let saved = english ? englishPercent : persianPercent
        let legacy = english ? englishSize : persianSize
        return saved.map { min(100, max(0, $0)) } ?? SubtitleScale.percent(points: legacy, fallback: app.settings.subtitleSize)
    }

    func size(_ language: SubtitleMode, height: CGFloat) -> CGFloat {
        SubtitleScale.size(percent: percent(language), height: height)
    }

    func slider(_ language: SubtitleMode) -> Binding<Double> {
        Binding(get: { Double(percent(language)) }, set: { value in
            if language == .english { englishPercent = Int(value.rounded()) }
            else { persianPercent = Int(value.rounded()) }
        })
    }
}

struct SubtitleAppearance: View {
    let englishFirst: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.loc) private var loc
    private var style = SubtitlePreferences()

    var body: some View {
        VStack(spacing: 12) {
            typography(.persian, font: style.$persianFont)
            Divider()
            typography(.english, font: style.$englishFont)
            Divider()
            Picker(loc(.subColor), selection: Binding(get: { app.settings.subtitleColor }, set: { value in
                app.update { $0.subtitleColor = value }
            })) {
                ForEach(SubtitleColor.allCases, id: \.self) { color in
                    Label {
                        Text(loc(color.label))
                    } icon: {
                        Image(systemName: "circle.fill").foregroundStyle(Color(nsColor: color.color))
                    }.tag(color)
                }
            }
            Picker(loc(.subBackground), selection: Binding(get: { app.settings.subtitleBackground }, set: { value in
                app.update { $0.subtitleBackground = value }
            })) {
                ForEach(SubtitleBackground.allCases, id: \.self) { Text(loc($0.label)).tag($0) }
            }
            sample
        }
        .pickerStyle(.menu)
        .padding(16)
    }

    private func typography(_ language: SubtitleMode, font: Binding<SubtitleFont>) -> some View {
        let title = loc(language.label)
        let label = "\(title) · \(loc(.subSize))"
        let value = loc.num(style.percent(language)) + (loc.lang == .en ? "%" : "٪")
        return VStack(spacing: 6) {
            HStack {
                Text(title).font(.app(15, .semibold))
                Spacer()
                Picker(loc(.subtitleFont), selection: font) {
                    ForEach(SubtitleFont.allCases, id: \.self) { face in
                        Text(face == .system ? loc(.systemFont) : face.rawValue).tag(face)
                    }
                }
                .labelsHidden()
                .accessibilityLabel("\(title) · \(loc(.subtitleFont))")
                .frame(width: 154)
            }
            HStack(spacing: 10) {
                Text(loc(.subSize)).font(.app(13))
                Slider(value: style.slider(language), in: 0...100)
                    .accessibilityLabel(label)
                    .accessibilityValue(value)
                Text(value).monospacedDigit().frame(width: 46, alignment: .trailing)
            }
        }
    }

    /// A live preview over a bright, busy picture, where the choice of background actually matters.
    private var sample: some View {
        let style = app.settings.subtitleBackground
        let plate = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let lines = SubtitleLines(persian: Loc(lang: .fa)(.sample), english: Loc(lang: .en)(.sample))
        return SubtitleText(lines: lines, englishFirst: englishFirst, height: 540)
            .shadow(color: .black.opacity(style == .none ? 1 : 0), radius: 2, y: 1)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background {
                if style.blurStrength > 0 {
                    plate.fill(style.blurStrength < 1 ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial))
                } else {
                    plate.fill(Color.black.opacity(style.plateOpacity))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 96)
            .background {
                LinearGradient(colors: [Color(hex: 0xF2A65A), Color(hex: 0xD9567B), Color(hex: 0x5B6CFF), Color(hex: 0x3FC1C9)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
