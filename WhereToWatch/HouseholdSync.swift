import CloudKit
import SwiftUI
import UIKit
import os

/// Shares the list of services with family through iCloud: one record in a
/// CloudKit zone that you own and share. Whoever accepts the invitation sees
/// the same list, and changes either of you make sync to both.
@MainActor
final class HouseholdSync: ObservableObject {
    static let shared = HouseholdSync()

    @Published private(set) var status: String?
    @Published private(set) var isMember = false
    @Published private(set) var participants: String?
    @Published private(set) var ownerName: String?
    @Published private(set) var working = false

    private let log = Logger(subsystem: "wheretowatch", category: "sync")
    private let zoneName = "WhereToWatch"
    private let recordName = "services"
    private let field = "providers"

    let container: CKContainer = {
        let id = (Bundle.main.object(forInfoDictionaryKey: "CloudKitContainerID") as? String)
            .flatMap { $0.contains("$(") ? nil : $0 } ?? "iCloud.com.mikemadden.wheretowatch"
        return CKContainer(identifier: id)
    }()

    private var ownZoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName) }

    /// The zone someone shared with you, if you've joined one.
    private var joinedZoneID: CKRecordZone.ID? {
        get {
            guard let owner = UserDefaults.standard.string(forKey: "joinedZoneOwner") else { return nil }
            return CKRecordZone.ID(zoneName: zoneName, ownerName: owner)
        }
        set { UserDefaults.standard.set(newValue?.ownerName, forKey: "joinedZoneOwner") }
    }

    private var activeDB: CKDatabase { joinedZoneID == nil ? container.privateCloudDatabase : container.sharedCloudDatabase }
    private var activeZoneID: CKRecordZone.ID { joinedZoneID ?? ownZoneID }
    private var recordID: CKRecord.ID { CKRecord.ID(recordName: recordName, zoneID: activeZoneID) }

    private var available: Bool {
        // Unsigned Simulator builds (screenshots) have no iCloud entitlement.
        Bundle.main.object(forInfoDictionaryKey: "CloudKitContainerID") != nil && !ProcessInfo.processInfo.arguments.contains("-noCloud")
    }

    // MARK: Pull / push

    /// True while this device has changes iCloud hasn't accepted yet, such as
    /// ones made offline. Kept across launches.
    private var unsent: Bool {
        get { UserDefaults.standard.bool(forKey: "servicesUnsent") }
        set { UserDefaults.standard.set(newValue, forKey: "servicesUnsent") }
    }
    private var sending = false

    /// Call after changing the list on this device.
    func servicesChanged() async {
        unsent = true
        await sendUnsent()
    }

    /// Sends the current list, one upload at a time, until iCloud has the latest.
    private func sendUnsent() async {
        guard available, !sending else { return }
        sending = true
        defer { sending = false }
        while unsent {
            let list = MyServices.shared.selected
            guard await push(list) else { return }
            if MyServices.shared.selected == list { unsent = false }
        }
    }

    /// Picks up the shared list (call on launch and when the app comes forward).
    func pull() async {
        guard available else { return }
        do {
            // Joined someone else's list?
            let zones = try await container.sharedCloudDatabase.allRecordZones()
            if let z = zones.first(where: { $0.zoneID.zoneName == zoneName }) {
                // Just joined: their list wins over whatever was here.
                if joinedZoneID?.ownerName != z.zoneID.ownerName { unsent = false }
                joinedZoneID = z.zoneID
            } else if joinedZoneID != nil {
                joinedZoneID = nil   // the owner stopped sharing or removed you
            }
            isMember = joinedZoneID != nil

            // Send changes made offline before anything can overwrite them.
            if unsent {
                await sendUnsent()
                await refreshShareInfo()
                return
            }

            let record = try await activeDB.record(for: recordID)
            // `unsent` again: a service may have been tapped while that loaded.
            if !unsent, let json = record[field] as? String, let data = json.data(using: .utf8),
               let list = try? JSONDecoder().decode([TMDB.Provider].self, from: data) {
                MyServices.shared.replace(with: list)
            }
            await refreshShareInfo()
            status = nil
        } catch let e as CKError where e.code == .unknownItem || e.code == .zoneNotFound {
            // Nothing saved yet: upload what this device has.
            if !isMember, !MyServices.shared.selected.isEmpty { await push(MyServices.shared.selected) }
        } catch {
            note(error)
        }
    }

    /// Returns whether iCloud accepted the list.
    @discardableResult
    func push(_ list: [TMDB.Provider]) async -> Bool {
        guard available, let data = try? JSONEncoder().encode(list),
              let json = String(data: data, encoding: .utf8) else { return false }
        do {
            if joinedZoneID == nil { try await ensureZone() }
            let record: CKRecord
            do {
                record = try await activeDB.record(for: recordID)
            } catch let e as CKError where e.code == .unknownItem {
                record = CKRecord(recordType: "Services", recordID: recordID)
            }
            record[field] = json as CKRecordValue
            let (saved, _) = try await activeDB.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
            // A rejected record is reported here, not thrown by the call itself.
            _ = try saved[record.recordID]?.get()
            status = nil
            return true
        } catch {
            note(error)
            return false
        }
    }

    private func ensureZone() async throws {
        _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [CKRecordZone(zoneID: ownZoneID)],
                                                                        deleting: [])
    }

    private func note(_ error: Error) {
        log.error("iCloud: \(error.localizedDescription)")
        if let e = error as? CKError, e.code == .notAuthenticated {
            status = "Sign in to iCloud to share services with family."
        } else {
            status = "iCloud: \(error.localizedDescription)"
        }
    }

    // MARK: Sharing

    private var shareID: CKRecord.ID { CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: ownZoneID) }

    private func existingShare() async -> CKShare? {
        try? await container.privateCloudDatabase.record(for: shareID) as? CKShare
    }

    private func refreshShareInfo() async {
        func name(_ p: CKShare.Participant) -> String? {
            if let c = p.userIdentity.nameComponents {
                return PersonNameComponentsFormatter.localizedString(from: c, style: .short)
            }
            return p.userIdentity.lookupInfo?.emailAddress
        }
        if let joined = joinedZoneID {
            let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: joined)
            if let share = try? await container.sharedCloudDatabase.record(for: id) as? CKShare {
                ownerName = name(share.owner)
            }
            participants = nil
        } else if let share = await existingShare() {
            let others = share.participants.filter { $0.role != .owner }.compactMap(name)
            participants = others.isEmpty ? nil : others.joined(separator: ", ")
        }
    }

    /// Creates (or reuses) the share and shows Apple's invite sheet.
    func share() async {
        guard available else { status = "iCloud isn't available in this build."; return }
        working = true
        defer { working = false }
        do {
            try await ensureZone()
            await push(MyServices.shared.selected)
            let share: CKShare
            if let existing = await existingShare() {
                share = existing
            } else {
                let s = CKShare(recordZoneID: ownZoneID)
                s[CKShare.SystemFieldKey.title] = "Our streaming services" as CKRecordValue
                s.publicPermission = .none
                let (results, _) = try await container.privateCloudDatabase.modifyRecords(saving: [s], deleting: [])
                guard let saved = try results[s.recordID]?.get() as? CKShare else { throw CKError(.internalError) }
                share = saved
            }
            if share.participants.count > 1 {
                present(share)
            } else {
                invite(share)
            }
        } catch {
            note(error)
        }
    }

    func accept(_ metadata: CKShare.Metadata) {
        Task {
            do {
                _ = try await container.accept(metadata)
                await pull()
            } catch {
                note(error)
            }
        }
    }

    private func invite(_ share: CKShare) {
        let provider = NSItemProvider()
        provider.registerCKShare(share, container: container, allowedSharingOptions: .standard)
        let config = UIActivityItemsConfiguration(itemProviders: [provider])
        config.metadataProvider = { key in key == .title ? "Our streaming services" : nil }
        show(UIActivityViewController(activityItemsConfiguration: config))
    }

    private func present(_ share: CKShare) {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowReadWrite, .allowPrivate]
        show(controller)
    }

    private func show(_ controller: UIViewController) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let p = top?.presentedViewController { top = p }
        guard let top else { return }
        if let pop = controller.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: 80, width: 1, height: 1)
        }
        top.present(controller, animated: true)
    }
}

// MARK: - App and scene delegates (for accepting invitations)

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Task { @MainActor in HouseholdSync.shared.accept(metadata) }
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            Task { @MainActor in HouseholdSync.shared.accept(metadata) }
        }
    }
}
