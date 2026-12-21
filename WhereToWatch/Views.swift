import SwiftUI

@main
struct WhereToWatchApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await HouseholdSync.shared.pull() } }
        }
    }
}

struct RootView: View {
    @AppStorage("tab") private var tab = "search"

    var body: some View {
        TabView(selection: $tab) {
            Tab("Search", systemImage: "magnifyingglass", value: "search") {
                NavigationStack { SearchView() }
            }
            Tab("On My Services", systemImage: "play.tv", value: "browse") {
                NavigationStack { BrowseView() }
            }
            Tab("Services", systemImage: "checklist", value: "services") {
                NavigationStack { ServicesView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

// MARK: - Availability cache

@MainActor
final class AvailabilityCache: ObservableObject {
    static let shared = AvailabilityCache()
    @Published private(set) var values: [String: TMDB.Availability?] = [:]
    /// Titles whose last lookup failed. They're looked up again next time.
    @Published private(set) var failed = Set<String>()
    private var inFlight: [String: Task<Void, Never>] = [:]

    func get(_ t: TMDB.Title) -> TMDB.Availability?? { values[t.key] }

    func load(_ t: TMDB.Title) async {
        guard values[t.key] == nil else { return }
        if let running = inFlight[t.key] { return await running.value }
        // Its own task, so scrolling the row away doesn't cancel the lookup.
        // Only a real answer is remembered: a failure isn't "not streaming".
        let task = Task {
            do {
                let a = try await TMDB.availability(t.kind, id: t.id)
                values.updateValue(a, forKey: t.key)
                failed.remove(t.key)
            } catch {
                failed.insert(t.key)
            }
            inFlight[t.key] = nil
        }
        inFlight[t.key] = task
        await task.value
    }
}

extension TMDB.Availability {
    /// Ways to watch without paying extra, given your services.
    @MainActor func onYourServices(_ mine: MyServices) -> [TMDB.Provider] {
        dedupe((flatrate ?? []) + (free ?? []) + (ads ?? [])).filter { mine.has($0) }
    }

    var freeToEveryone: [TMDB.Provider] { dedupe((free ?? []) + (ads ?? [])) }
}

func dedupe(_ list: [TMDB.Provider]) -> [TMDB.Provider] {
    var seen = Set<String>()
    return list.sorted { ($0.displayPriority ?? 999) < ($1.displayPriority ?? 999) }.filter {
        seen.insert(MyServices.baseName($0.providerName)).inserted
    }
}

// MARK: - Search

struct SearchView: View {
    @ObservedObject private var mine = MyServices.shared
    @State private var query = ""
    @State private var results: [TMDB.Title] = []
    @State private var trending: [TMDB.Title] = []
    @State private var error: String?
    @State private var searching = false

    var body: some View {
        List {
            if mine.selected.isEmpty {
                Section {
                    NavigationLink { ServicesView() } label: {
                        Label("Pick the services you have, so results show where you can watch for free.",
                              systemImage: "checklist")
                    }
                }
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
            if query.isEmpty {
                if !trending.isEmpty {
                    Section("Trending this week") {
                        ForEach(trending) { t in TitleLink(title: t) }
                    }
                }
            } else {
                if results.isEmpty && !searching {
                    ContentUnavailableView.search(text: query)
                }
                ForEach(results) { t in TitleLink(title: t) }
            }
            Section {
                Attribution()
            }
        }
        .navigationTitle("Where to Watch")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Movie or show")
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else { results = []; return }
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            searching = true
            defer { searching = false }
            do {
                results = try await TMDB.search(q)
                error = nil
            } catch is CancellationError {
            } catch {
                if (error as? URLError)?.code != .cancelled { self.error = error.localizedDescription }
            }
        }
        .task {
            guard trending.isEmpty else { return }
            do { trending = try await TMDB.trending() } catch { self.error = error.localizedDescription }
        }
    }
}

struct TitleLink: View {
    let title: TMDB.Title
    var body: some View {
        NavigationLink { TitleDetailView(title: title) } label: { TitleRow(title: title) }
    }
}

struct TitleRow: View {
    let title: TMDB.Title
    @ObservedObject private var cache = AvailabilityCache.shared
    @ObservedObject private var mine = MyServices.shared

    var body: some View {
        HStack(spacing: 12) {
            Poster(path: title.posterPath, width: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.displayTitle).font(.headline).lineLimit(2)
                Text([title.kind == .tv ? "TV" : "Movie", title.year].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                badge
            }
        }
        .task { await cache.load(title) }
    }

    @ViewBuilder private var badge: some View {
        if let entry = cache.get(title) {
            if let a = entry {
                let yours = a.onYourServices(mine)
                if !yours.isEmpty {
                    Label(yours.map(\.providerName).joined(separator: ", "), systemImage: "checkmark.circle.fill")
                        .font(.caption.bold()).foregroundStyle(.green).lineLimit(1)
                } else if let f = a.freeToEveryone.first {
                    Label("Free on \(f.providerName)", systemImage: "gift").font(.caption).foregroundStyle(.blue)
                } else if let s = dedupe(a.flatrate ?? []).first {
                    Text("On \(s.providerName)").font(.caption).foregroundStyle(.orange)
                } else if (a.rent ?? []).isEmpty && (a.buy ?? []).isEmpty {
                    Text("Not streaming").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Rent or buy").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Not streaming").font(.caption).foregroundStyle(.secondary)
            }
        } else if cache.failed.contains(title.key) {
            Text("Couldn't check").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct Poster: View {
    let path: String?
    let width: CGFloat
    var body: some View {
        AsyncImage(url: TMDB.image(path, width: width > 100 ? 342 : 185)) { img in
            img.resizable().aspectRatio(2 / 3, contentMode: .fill)
        } placeholder: {
            Rectangle().fill(.quaternary)
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Detail

struct TitleDetailView: View {
    let title: TMDB.Title
    @ObservedObject private var cache = AvailabilityCache.shared
    @ObservedObject private var mine = MyServices.shared
    @State private var details: TMDB.Details?

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 14) {
                    Poster(path: title.posterPath, width: 110)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title.displayTitle).font(.title2.bold())
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                        if let r = title.voteAverage, r > 0 {
                            Label(String(format: "%.1f", r), systemImage: "star.fill")
                                .font(.subheadline).foregroundStyle(.yellow)
                        }
                    }
                }
                if let o = details?.overview ?? title.overview, !o.isEmpty {
                    Text(o).font(.callout)
                }
            }

            switch cache.get(title) {
            case .none:
                Section {
                    if cache.failed.contains(title.key) {
                        Text("Couldn't check where this is streaming.").foregroundStyle(.secondary)
                        Button("Try again") { Task { await cache.load(title) } }
                    } else {
                        ProgressView()
                    }
                }
            case .some(.none):
                Section { Text("No streaming, rental or purchase options listed in the US.").foregroundStyle(.secondary) }
            case .some(.some(let a)):
                availabilitySections(a)
            }

            Section { Attribution() }
        }
        .navigationTitle(title.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await cache.load(title)
            details = try? await TMDB.details(title.kind, id: title.id)
        }
    }

    private var subtitle: String {
        var parts = [title.kind == .tv ? "TV series" : "Movie"]
        if let y = title.year { parts.append(y) }
        if let n = details?.numberOfSeasons { parts.append("\(n) season\(n == 1 ? "" : "s")") }
        if let m = details?.runtime, m > 0 { parts.append("\(m / 60)h \(m % 60)m") }
        if let g = details?.genres?.prefix(2).map(\.name), !g.isEmpty { parts.append(g.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func availabilitySections(_ a: TMDB.Availability) -> some View {
        let yours = a.onYourServices(mine)
        let yourBases = Set(yours.map { MyServices.baseName($0.providerName) })
        let free = a.freeToEveryone.filter { !yourBases.contains(MyServices.baseName($0.providerName)) }
        let other = dedupe(a.flatrate ?? []).filter { !mine.has($0) }

        Section {
            if yours.isEmpty {
                Text(mine.selected.isEmpty ? "Pick your services on the Services tab." : "Not on any of your services.")
                    .foregroundStyle(.secondary)
            }
            ForEach(yours) { ProviderRow(provider: $0, note: "Included") }
        } header: {
            Text("On your services")
        }
        if !free.isEmpty {
            Section("Free (with ads or a library card)") {
                ForEach(free) { ProviderRow(provider: $0, note: "Free") }
            }
        }
        if !other.isEmpty {
            Section("Other subscriptions") {
                ForEach(other) { ProviderRow(provider: $0, note: nil) }
            }
        }
        if !(a.rent ?? []).isEmpty {
            Section("Rent") { ForEach(dedupe(a.rent ?? [])) { ProviderRow(provider: $0, note: nil) } }
        }
        if !(a.buy ?? []).isEmpty {
            Section("Buy") { ForEach(dedupe(a.buy ?? [])) { ProviderRow(provider: $0, note: nil) } }
        }
        if let link = a.link, let url = URL(string: link) {
            Section {
                Link(destination: url) {
                    Label("Prices and links on TMDB", systemImage: "arrow.up.right.square")
                }
            }
        }
    }
}

struct ProviderRow: View {
    let provider: TMDB.Provider
    let note: String?
    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: TMDB.image(provider.logoPath, width: 92)) { img in
                img.resizable().scaledToFit()
            } placeholder: {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
            }
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(provider.providerName)
            Spacer()
            if let note { Text(note).font(.caption.bold()).foregroundStyle(.green) }
        }
    }
}

// MARK: - Browse my services

struct BrowseView: View {
    @ObservedObject private var mine = MyServices.shared
    @State private var kind = TMDB.Kind.tv
    @State private var titles: [TMDB.Title] = []
    @State private var page = 1
    @State private var error: String?
    @State private var only: Int? = nil

    private var providerIDs: [Int] { only.map { [$0] } ?? mine.ids }

    var body: some View {
        List {
            Section {
                Picker("Type", selection: $kind) {
                    Text("Shows").tag(TMDB.Kind.tv)
                    Text("Movies").tag(TMDB.Kind.movie)
                }
                .pickerStyle(.segmented)
                if !mine.selected.isEmpty {
                    Picker("Service", selection: $only) {
                        Text("All my services").tag(Int?.none)
                        ForEach(mine.selected) { Text($0.providerName).tag(Optional($0.providerId)) }
                    }
                }
            }
            if mine.selected.isEmpty {
                Text("Pick your services on the Services tab to see what's popular on them.").foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
            ForEach(titles) { t in TitleLink(title: t) }
            if !titles.isEmpty {
                Button("Load more") { Task { await load(reset: false) } }
            }
        }
        .navigationTitle("Popular on My Services")
        .task(id: "\(kind.rawValue)-\(providerIDs)") { await load(reset: true) }
        .refreshable { await load(reset: true) }
    }

    private func load(reset: Bool) async {
        if reset { page = 1 } else { page += 1 }
        do {
            let next = try await TMDB.discover(kind, providers: providerIDs, page: page)
            titles = reset ? next : titles + next.filter { n in !titles.contains { $0.id == n.id } }
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Services

struct ServicesView: View {
    @ObservedObject private var mine = MyServices.shared
    @ObservedObject private var household = HouseholdSync.shared
    @State private var all: [TMDB.Provider] = []
    @State private var filter = ""
    @State private var error: String?
    @AppStorage("tmdbTokenOverride") private var tokenOverride = ""

    private var shown: [TMDB.Provider] {
        let f = filter.trimmingCharacters(in: .whitespaces)
        return f.isEmpty ? all : all.filter { $0.providerName.localizedCaseInsensitiveContains(f) }
    }

    var body: some View {
        List {
            familySection
            if !mine.selected.isEmpty {
                Section {
                    ForEach(mine.selected) { p in serviceRow(p, signIn: true) }
                } header: {
                    Text("Yours")
                } footer: {
                    Text("Sign in opens the service's app or sign-in page, where your iPhone offers the saved login. To share logins with family, put them in a shared group in the Passwords app; this app never sees them.")
                }
            }
            Section {
                if all.isEmpty && error == nil { ProgressView() }
                if let error { Text(error).foregroundStyle(.red) }
                ForEach(shown.filter { !mine.isSelected($0) }) { p in serviceRow(p) }
            } header: {
                Text("All services")
            } footer: {
                Text("Sorted by popularity. The free library services (Kanopy, Hoopla) work with a DC Public Library card. Your picks sync to your other devices through iCloud.")
            }
            Section {
                TextField("TMDB API Read Access Token (optional)", text: $tokenOverride)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .font(.caption.monospaced())
            } header: {
                Text("Advanced")
            } footer: {
                Text("Only needed if the built-in key stops working.")
            }
        }
        .navigationTitle("My Services")
        .refreshable { await household.pull() }
        .searchable(text: $filter, prompt: "Find a service")
        .task {
            guard all.isEmpty else { return }
            do { all = try await TMDB.allProviders() } catch { self.error = error.localizedDescription }
        }
    }

    @ViewBuilder private var familySection: some View {
        Section {
            if household.isMember {
                Label("Shared by \(household.ownerName ?? "family")", systemImage: "person.2.fill")
            } else {
                Button {
                    Task { await household.share() }
                } label: {
                    HStack {
                        Label("Share with family", systemImage: "person.crop.circle.badge.plus")
                        Spacer()
                        if household.working { ProgressView() }
                    }
                }
                if let who = household.participants {
                    LabeledContent("Shared with", value: who)
                }
            }
            if let status = household.status {
                Text(status).font(.caption).foregroundStyle(.orange)
            }
        } header: {
            Text("Family")
        } footer: {
            Text(household.isMember
                 ? "This list is shared. Changes you make here update everyone's."
                 : "Send an invitation once; whoever accepts sees this same list, and changes either of you make sync to both.")
        }
    }

    private func serviceRow(_ p: TMDB.Provider, signIn: Bool = false) -> some View {
        HStack {
            Button { mine.toggle(p) } label: {
                HStack {
                    ProviderRow(provider: p, note: nil)
                    Image(systemName: mine.isSelected(p) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(mine.isSelected(p) ? Color.green : Color.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.primary)
            if signIn {
                Link("Sign in", destination: SignIn.url(for: p))
                    .font(.caption.bold())
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }
}

struct Attribution: View {
    var body: some View {
        Text("Movie data from TMDB; streaming availability from JustWatch. This app uses the TMDB API but is not endorsed or certified by TMDB.")
            .font(.caption2).foregroundStyle(.secondary)
    }
}
