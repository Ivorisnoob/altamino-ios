import AminoKit
import Foundation
import Observation

/// The communities the user has joined.
@MainActor
@Observable
public final class CommunityList {
    public private(set) var communities: [Community] = []
    public private(set) var state: LoadState = .idle

    @ObservationIgnored private let session: AminoSession

    init(session: AminoSession) {
        self.session = session
    }

    public func load() async {
        guard !state.isLoading else { return }
        state = .loading
        do {
            communities = try await session.client.joinedCommunities()
            state = .loaded
        } catch is CancellationError {
            state = communities.isEmpty ? .idle : .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }
}
