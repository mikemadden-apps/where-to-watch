import AppIntents

/// "Hey Siri, where to watch in Where to Watch" → Siri asks for the title.
struct WhereToWatchIntent: AppIntent {
    static var title: LocalizedStringResource = "Where to Watch"
    static var description = IntentDescription("Finds where a movie or show is streaming, starting with your services.")

    @Parameter(title: "Movie or show", requestValueDialog: "What do you want to watch?")
    var query: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let t = try await TMDB.search(query).first else {
            return .result(dialog: "I couldn't find \(query).")
        }
        let name = [t.displayTitle, t.year.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")
        guard let a = try await TMDB.availability(t.kind, id: t.id) else {
            return .result(dialog: "\(name) isn't streaming anywhere in the US right now.")
        }
        let yours = a.onYourServices(MyServices.shared).map(\.providerName)
        if !yours.isEmpty {
            return .result(dialog: "\(name) is on \(yours.joined(separator: " and ")).")
        }
        if let free = a.freeToEveryone.first {
            return .result(dialog: "\(name) isn't on your services, but it's free on \(free.providerName).")
        }
        if let other = dedupe(a.flatrate ?? []).first {
            return .result(dialog: "\(name) isn't on your services. It's streaming on \(other.providerName).")
        }
        if let rent = dedupe(a.rent ?? []).first {
            return .result(dialog: "\(name) isn't streaming, but you can rent it on \(rent.providerName).")
        }
        return .result(dialog: "\(name) isn't streaming anywhere in the US right now.")
    }
}

struct WhereToWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WhereToWatchIntent(),
                    phrases: ["Where to watch in \(.applicationName)",
                              "Find a show in \(.applicationName)"],
                    shortTitle: "Where to Watch",
                    systemImageName: "play.tv")
    }
}
