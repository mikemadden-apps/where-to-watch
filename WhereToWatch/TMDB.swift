import Foundation

/// The Movie Database API (themoviedb.org). Streaming availability comes
/// from TMDB's "watch providers" data, which is supplied by JustWatch.
struct TMDB {
    static let region = "US"

    static var token: String? {
        if let t = UserDefaults.standard.string(forKey: "tmdbTokenOverride"), !t.isEmpty { return t }
        if let t = Bundle.main.object(forInfoDictionaryKey: "TMDBToken") as? String,
           !t.isEmpty, !t.contains("$(") { return t }
        return nil
    }

    enum APIError: LocalizedError {
        case noToken, http(Int)
        var errorDescription: String? {
            switch self {
            case .noToken: return "No TMDB key. Add the TMDB_TOKEN secret to the repo and rebuild, or paste a token at the bottom of the Services tab."
            case .http(401): return "TMDB rejected the key (401). Check the API Read Access Token."
            case .http(let c): return "TMDB error \(c). Try again."
            }
        }
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    static func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        guard let token else { throw APIError.noToken }
        var comps = URLComponents(string: "https://api.themoviedb.org/3/" + path)!
        comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw APIError.http(status) }
        return try decoder.decode(T.self, from: data)
    }

    static func image(_ path: String?, width: Int = 185) -> URL? {
        guard let path else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w\(width)\(path)")
    }

    // MARK: Titles

    enum Kind: String, Codable { case movie, tv }

    struct Title: Identifiable, Hashable, Decodable {
        let id: Int
        let mediaType: String?
        let title: String?
        let name: String?
        let releaseDate: String?
        let firstAirDate: String?
        let posterPath: String?
        let overview: String?
        let voteAverage: Double?

        var kind: Kind { mediaType == "tv" || (title == nil && name != nil) ? .tv : .movie }
        var displayTitle: String { title ?? name ?? "Untitled" }
        var year: String? {
            let d = releaseDate ?? firstAirDate ?? ""
            return d.count >= 4 ? String(d.prefix(4)) : nil
        }
        var key: String { "\(kind.rawValue):\(id)" }
    }

    private struct Page: Decodable { let results: [Title] }

    static func search(_ query: String) async throws -> [Title] {
        let p: Page = try await get("search/multi", ["query": query, "include_adult": "false", "language": "en-US"])
        return p.results.filter { $0.mediaType == "movie" || $0.mediaType == "tv" }
    }

    static func trending() async throws -> [Title] {
        let p: Page = try await get("trending/all/week", ["language": "en-US"])
        return p.results.filter { $0.mediaType == "movie" || $0.mediaType == "tv" }
    }

    /// Popular titles on any of the given services.
    static func discover(_ kind: Kind, providers: [Int], page: Int = 1) async throws -> [Title] {
        guard !providers.isEmpty else { return [] }
        let p: Page = try await get("discover/\(kind.rawValue)", [
            "with_watch_providers": providers.map(String.init).joined(separator: "|"),
            "watch_region": region,
            "with_watch_monetization_types": "flatrate|free|ads",
            "sort_by": "popularity.desc",
            "language": "en-US",
            "page": String(page),
        ])
        return p.results.map {
            Title(id: $0.id, mediaType: kind.rawValue, title: $0.title, name: $0.name, releaseDate: $0.releaseDate,
                  firstAirDate: $0.firstAirDate, posterPath: $0.posterPath, overview: $0.overview,
                  voteAverage: $0.voteAverage)
        }
    }

    // MARK: Providers

    struct Provider: Identifiable, Hashable, Codable {
        let providerId: Int
        let providerName: String
        let logoPath: String?
        let displayPriority: Int?
        var id: Int { providerId }
    }

    struct Availability: Decodable {
        let link: String?
        let flatrate: [Provider]?
        let free: [Provider]?
        let ads: [Provider]?
        let rent: [Provider]?
        let buy: [Provider]?
    }

    private struct ProvidersResponse: Decodable { let results: [String: Availability] }

    static func availability(_ kind: Kind, id: Int) async throws -> Availability? {
        let r: ProvidersResponse = try await get("\(kind.rawValue)/\(id)/watch/providers")
        return r.results[region]
    }

    private struct ProviderList: Decodable { let results: [Provider] }

    /// Every streaming service TMDB knows about in the US (movies + TV).
    static func allProviders() async throws -> [Provider] {
        async let m: ProviderList = get("watch/providers/movie", ["watch_region": region, "language": "en-US"])
        async let t: ProviderList = get("watch/providers/tv", ["watch_region": region, "language": "en-US"])
        var seen = Set<Int>()
        var out: [Provider] = []
        for p in try await m.results + t.results where !seen.contains(p.providerId) {
            seen.insert(p.providerId)
            out.append(p)
        }
        return out.sorted { ($0.displayPriority ?? 999, $0.providerName) < ($1.displayPriority ?? 999, $1.providerName) }
    }

    struct Details: Decodable {
        let overview: String?
        let runtime: Int?
        let numberOfSeasons: Int?
        let genres: [Genre]?
        let tagline: String?
        struct Genre: Decodable { let name: String }
    }

    static func details(_ kind: Kind, id: Int) async throws -> Details {
        try await get("\(kind.rawValue)/\(id)", ["language": "en-US"])
    }
}
