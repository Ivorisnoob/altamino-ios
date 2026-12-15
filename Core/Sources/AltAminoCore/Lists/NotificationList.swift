import AminoKit
import Foundation
import Observation

/// Notifications from everywhere: global ones plus each joined community's, newest first.
@MainActor
@Observable
public final class NotificationList {
    public private(set) var items: [AppNotification] = []
    public private(set) var state: LoadState = .idle
    @ObservationIgnored private let session: AminoSession

    public init(session: AminoSession) {
        self.session = session
    }

    public func load(communities: [Int]) async {
        guard !state.isLoading else { return }
        state = .loading
        let client = session.client
        let all = await withTaskGroup(of: [AppNotification].self) { group in
            for ndc in [0] + communities {
                group.addTask { (try? await client.notifications(ndcId: ndc, size: 25)) ?? [] }
            }
            var all: [AppNotification] = []
            for await page in group { all += page }
            return all
        }
        var seen = Set<String>()
        items = all.filter { seen.insert($0.id).inserted }.sorted { $0.createdTime > $1.createdTime }
        state = .loaded
        for ndc in [0] + communities {
            Task { try? await client.markNotificationsChecked(ndcId: ndc) }
        }
    }
}
