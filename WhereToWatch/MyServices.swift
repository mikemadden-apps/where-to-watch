import Foundation
import SwiftUI

/// The services you have. Shared with family through iCloud (HouseholdSync),
/// and cached on each device.
@MainActor
final class MyServices: ObservableObject {
    static let shared = MyServices()

    @Published private(set) var selected: [TMDB.Provider] = []

    private let key = "myServices"
    private let kvs = NSUbiquitousKeyValueStore.default

    private init() {
        load()
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                               object: kvs, queue: .main) { _ in
            MainActor.assumeIsolated { MyServices.shared.load() }
        }
        kvs.synchronize()
    }

    private func load() {
        let data = kvs.data(forKey: key) ?? UserDefaults.standard.data(forKey: key)
        if let data, let list = try? JSONDecoder().decode([TMDB.Provider].self, from: data) {
            selected = list
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(selected) else { return }
        kvs.set(data, forKey: key)
        kvs.synchronize()
        UserDefaults.standard.set(data, forKey: key)
    }

    func isSelected(_ p: TMDB.Provider) -> Bool { selected.contains { $0.providerId == p.providerId } }

    func toggle(_ p: TMDB.Provider) {
        if isSelected(p) { selected.removeAll { $0.providerId == p.providerId } } else { selected.append(p) }
        save()
        let list = selected
        Task { await HouseholdSync.shared.push(list) }
    }

    /// The family's shared list arrived from iCloud.
    func replace(with list: [TMDB.Provider]) {
        guard list != selected else { return }
        selected = list
        save()
    }

    var ids: [Int] { selected.map(\.providerId) }

    /// "Netflix Standard with Ads" and "Netflix" are the same service for
    /// this purpose; add-on channels (e.g. "… Amazon Channel") are not.
    nonisolated static func baseName(_ name: String) -> String {
        var n = name.lowercased()
        for suffix in [" standard with ads", " basic with ads", " with ads", " premium plus", " premium",
                       " essential", " ad-free", " ad free", " plus"] where n.hasSuffix(suffix) {
            n.removeLast(suffix.count)
        }
        return n.replacingOccurrences(of: "+", with: "").trimmingCharacters(in: .whitespaces)
    }

    func has(_ p: TMDB.Provider) -> Bool {
        if isSelected(p) { return true }
        let base = Self.baseName(p.providerName)
        return selected.contains { Self.baseName($0.providerName) == base }
    }
}
