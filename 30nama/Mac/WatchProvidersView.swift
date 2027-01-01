import SwiftUI

struct WatchProvidersView: View {
    let post: Post
    let canPlay: Bool
    @Environment(AppModel.self) private var app
    @Environment(MacNav.self) private var nav
    @Environment(\.loc) private var loc
    @AppStorage(TMDBRegion.preference) private var region = TMDBRegion.us
    @State private var availability: WatchAvailability?
    @State private var failed = false
    @State private var missing = false
    @State private var attempt = 0

    private var sample: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["NAMA_TMDB_SAMPLE"] == "1"
        #else
        return false
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(loc(canPlay ? .streamReady : post.hasStream ? .streamListed : .streamUnknown),
                  systemImage: canPlay ? "play.circle.fill" : "info.circle")
                .font(.app(14, .medium)).foregroundStyle(Theme.text2)
            Divider()
            HStack(spacing: 8) {
                Text(loc(.watchElsewhere)).font(.app(19, .bold))
                Spacer()
                ForEach(TMDBRegion.allCases, id: \.self) { choice in
                    PillChoice(title: loc(choice.label), selected: region == choice) { region = choice }
                        .accessibilityAddTraits(region == choice ? .isSelected : [])
                }
            }
            if !sample && TMDBStore.key == nil {
                HStack(spacing: 16) {
                    Text(loc(.watchKeyHint)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(loc(.settings)) { nav.go(.settings) }.buttonStyle(GlassButtonStyle(height: 32))
                }
            } else if missing {
                Text(loc(.watchNotFound)).foregroundStyle(Theme.text2)
            } else if let availability {
                countryDetails(availability[region])
            } else if failed {
                HStack {
                    Text(loc(.watchError)).foregroundStyle(Theme.text2)
                    Button(loc(.retry)) { attempt += 1 }.buttonStyle(GlassButtonStyle(height: 30))
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .font(.app(14))
        .foregroundStyle(Theme.text1)
        .padding(20)
        .background(Theme.bg1.opacity(0.82), in: RoundedRectangle(cornerRadius: 18))
        .task(id: attempt) { await load() }
    }

    @ViewBuilder
    private func countryDetails(_ country: WatchAvailability.Country) -> some View {
        if country.providers.isEmpty {
            Text(loc(.watchEmpty)).foregroundStyle(Theme.text2)
        } else {
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 12) {
                ForEach(WatchAvailability.Offer.allCases, id: \.self) { offer in
                    if let providers = country.providers[offer] {
                        GridRow {
                            Text(loc(offer.label)).font(.app(14, .semibold)).foregroundStyle(Theme.text2)
                            FlowLayout(spacing: 8) {
                                ForEach(providers, id: \.self) { name in
                                    Text(verbatim: name).font(.app(13, .medium))
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(Color.white.opacity(0.1), in: Capsule())
                                }
                            }
                        }
                    }
                }
            }
        }
        HStack {
            Text(loc(sample ? .watchSample : .watchSource)).font(.app(12)).foregroundStyle(Theme.text2)
            Spacer()
            if let link = country.link {
                Link(destination: link) {
                    Label("\(loc(.openIn)) TMDB", systemImage: "arrow.up.right.square")
                }.buttonStyle(.plain)
            }
        }
    }

    private func load() async {
        failed = false
        missing = false
        availability = nil
        #if DEBUG
        if sample {
            availability = WatchAvailability(JSON(["results": [
                "CA": ["flatrate": [["provider_name": "Example CA"]], "rent": [["provider_name": "Sample Cinema"]]],
                "US": ["ads": [["provider_name": "Example US"]], "buy": [["provider_name": "Sample Cinema"]]]
            ]]))
            return
        }
        #endif
        guard let key = TMDBStore.key else { return }
        guard !app.inIran else { failed = true; return }
        guard let id = await TMDBStore.shared.info(for: post, lang: loc.lang)?.tmdbID else {
            guard !Task.isCancelled else { return }
            missing = TMDBStore.titleMissing(post)
            failed = !missing
            return
        }
        guard !Task.isCancelled else { return }
        let result = await WatchAvailability.load(id: id, isSeries: post.isSeries, key: key,
                                                  folder: TMDBStore.folder, transport: APIClient.urlSessionTransport())
        guard !Task.isCancelled else { return }
        availability = result
        failed = result == nil
    }
}
