import SwiftUI
import YTMKit

/// Drill-down browse page for Explore buttons (Charts, New Releases, Moods & Genres) and See All links.
/// Charts (`FEmusic_charts`) default to Global (`ZZ`) with a region picker in the toolbar.
struct BrowseDetailView: View {
    let ytm: YTMClient
    let browseID: String
    let params: String?
    let initialTitle: String?
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player

    @State private var page: BrowsePage?
    @State private var selectedCountry: String?
    @State private var countries: [ChartCountry] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var regionError: String?
    @State private var regionTask: Task<Void, Never>?

    private var isCharts: Bool {
        browseID == "FEmusic_charts"
    }

    init(
        ytm: YTMClient,
        browseID: String,
        params: String?,
        initialTitle: String?,
        onNavigate: @escaping (NavigationRoute) -> Void
    ) {
        self.ytm = ytm
        self.browseID = browseID
        self.params = params
        self.initialTitle = initialTitle
        self.onNavigate = onNavigate
        _selectedCountry = State(initialValue: browseID == "FEmusic_charts" ? "ZZ" : nil)
    }

    private var activeCountryLabel: String {
        let code = selectedCountry ?? "ZZ"
        if let matched = availableCountries.first(where: { $0.code == code }) {
            return matched.name
        }
        return code == "ZZ" ? String(localized: "Global") : code
    }

    private var availableCountries: [ChartCountry] {
        if !countries.isEmpty { return countries }
        return Self.fallbackChartCountries
    }

    var body: some View {
        Group {
            if isLoading && page == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, page == nil {
                ContentUnavailableView {
                    Label("Couldn't Load Page", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
            } else if let page {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(page.shelves) { shelf in
                            ShelfSectionView(shelf: shelf, isDetailPage: true, onNavigate: onNavigate)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, player.current != nil ? 92 : 24)
                }
                .overlay {
                    if isLoading {
                        ProgressView()
                            .padding(14)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .refreshable {
                    await load()
                }
            }
        }
        .navigationTitle(page?.title ?? initialTitle ?? "")
        .navigationBarTitleDisplayMode(.large)
        .toolbarVisibility(.visible, for: .navigationBar)
        .toolbar {
            if isCharts {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(availableCountries) { country in
                            Button {
                                guard selectedCountry != country.code else { return }
                                let previousCountry = selectedCountry
                                selectedCountry = country.code
                                regionTask?.cancel()
                                regionTask = Task {
                                    let ok = await load(showAlertOnFailure: true)
                                    if !ok && !Task.isCancelled {
                                        selectedCountry = previousCountry
                                    }
                                }
                            } label: {
                                if (selectedCountry ?? "ZZ") == country.code {
                                    Label(country.name, systemImage: "checkmark")
                                } else {
                                    Text(country.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                                .font(.subheadline)
                            Text(activeCountryLabel)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                        }
                    }
                    .accessibilityLabel("Chart Region")
                }
            }
        }
        .task(id: "\(browseID)|\(params ?? "")") {
            regionTask?.cancel()
            regionTask = nil
            page = nil
            countries = []
            selectedCountry = isCharts ? "ZZ" : nil
            errorMessage = nil
            _ = await load()
        }
        .onDisappear {
            regionTask?.cancel()
        }
        .alert("Couldn't Load Page", isPresented: Binding(
            get: { regionError != nil },
            set: { if !$0 { regionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let regionError {
                Text(regionError)
            }
        }
    }

    @discardableResult
    private func load(showAlertOnFailure: Bool = false) async -> Bool {
        let targetCountry = isCharts ? (selectedCountry ?? "ZZ") : nil
        isLoading = true
        errorMessage = nil
        do {
            let fetched = try await ytm.browse(
                browseID,
                params: isCharts ? nil : params,
                country: targetCountry
            )
            guard !Task.isCancelled else { return false }
            page = fetched
            if !fetched.countries.isEmpty {
                countries = fetched.countries
            }
            isLoading = false
            return true
        } catch {
            guard !Task.isCancelled else { return false }
            if showAlertOnFailure && page != nil {
                regionError = error.localizedDescription
            } else {
                errorMessage = error.localizedDescription
            }
            isLoading = false
            return false
        }
    }

    private static var fallbackChartCountries: [ChartCountry] {
        let locale = Locale.current
        func localizedName(_ code: String) -> String {
            if code == "ZZ" { return String(localized: "Global") }
            return locale.localizedString(forRegionCode: code) ?? code
        }
        return ["ZZ", "US", "JP", "KR", "TW", "HK", "GB", "CA", "AU", "DE", "FR"].map {
            ChartCountry(code: $0, name: localizedName($0), isSelected: $0 == "ZZ")
        }
    }
}
