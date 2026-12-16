import Foundation

/// Where to sign in to each service. The app never sees or stores a password:
/// it opens the service's sign-in page (or its app, if the app claims that
/// link), and iCloud Keychain AutoFill offers the login, including logins in a
/// shared password group in the Passwords app.
enum SignIn {
    /// Keys are matched against `MyServices.baseName` as a prefix, in order,
    /// so more specific names come first.
    private static let pages: [(String, String)] = [
        ("netflix", "https://www.netflix.com/login"),
        ("amazon prime video", "https://www.amazon.com/gp/video/storefront"),
        ("amazon video", "https://www.amazon.com/gp/video/storefront"),
        ("disney", "https://www.disneyplus.com/login"),
        ("hulu", "https://www.hulu.com/login"),
        ("hbo max", "https://play.hbomax.com/signIn"),
        ("max", "https://play.hbomax.com/signIn"),
        ("apple tv", "https://tv.apple.com"),
        ("paramount", "https://www.paramountplus.com/account/signin/"),
        ("peacock", "https://www.peacocktv.com/signin"),
        ("youtube tv", "https://tv.youtube.com"),
        ("youtube", "https://www.youtube.com"),
        ("starz", "https://www.starz.com/us/en/login"),
        ("mgm", "https://www.mgmplus.com"),
        ("amc", "https://www.amcplus.com/login"),
        ("britbox", "https://www.britbox.com/us/account/signin"),
        ("acorn tv", "https://acorn.tv/signin"),
        ("criterion channel", "https://www.criterionchannel.com/login"),
        ("mubi", "https://mubi.com/login"),
        ("crunchyroll", "https://www.crunchyroll.com/login"),
        ("kanopy", "https://www.kanopy.com/en/login"),
        ("hoopla", "https://www.hoopladigital.com/login"),
        ("philo", "https://www.philo.com/login"),
        ("sling", "https://watch.sling.com"),
        ("fubotv", "https://www.fubo.tv/signin"),
        ("tubi", "https://tubitv.com/login"),
        ("pluto", "https://pluto.tv"),
        ("the roku channel", "https://therokuchannel.roku.com"),
    ]

    static func url(for provider: TMDB.Provider) -> URL {
        let base = MyServices.baseName(provider.providerName)
        // Add-on channels are signed into through the store that sells them.
        if base.contains("amazon channel") { return URL(string: "https://www.amazon.com/gp/video/storefront")! }
        if base.contains("apple tv channel") { return URL(string: "https://tv.apple.com")! }
        if let hit = pages.first(where: { base.hasPrefix($0.0) }), let url = URL(string: hit.1) { return url }
        // Unknown service: a web search for its sign-in page.
        var c = URLComponents(string: "https://duckduckgo.com/")!
        c.queryItems = [URLQueryItem(name: "q", value: "\(provider.providerName) sign in")]
        return c.url!
    }
}
