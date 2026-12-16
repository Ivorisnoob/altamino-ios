import AltAminoCore
import SwiftUI

/// Who a list of people is: followers, following, or a chat's members.
struct PeopleRoute: Hashable {
    enum Kind: Hashable { case followers, following, chatMembers(threadId: String) }
    let kind: Kind
    let uid: String
    let ndcId: Int

    var title: String {
        switch kind {
        case .followers: "Followers"
        case .following: "Following"
        case .chatMembers: "Members"
        }
    }
}

struct PeopleListView: View {
    @Environment(AminoSession.self) private var session
    let route: PeopleRoute
    @State private var people: [UserProfile] = []
    @State private var state: LoadState = .idle
    @State private var canLoadMore = true
    @State private var filter = ""

    private static let pageSize = 50

    var body: some View {
        List {
            ForEach(shown) { person in
                NavigationLink(value: ProfileRoute(uid: person.uid, ndcId: route.ndcId, preview: person)) {
                    HStack(spacing: 12) {
                        Avatar(user: person, size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                NameText(user: person, font: .system(size: 16, weight: .semibold))
                                if route.ndcId != 0, person.level > 0 { LevelBadge(level: person.level) }
                            }
                            if !person.bio.isEmpty {
                                Text(AltMark.plain(person.bio)).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                            }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .onAppear {
                    if person.id == people.last?.id { Task { await load(more: true) } }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .searchable(text: $filter, prompt: "Search")
        .overlay {
            if people.isEmpty {
                if state.isLoading || state == .idle {
                    ProgressView()
                } else {
                    ContentUnavailableView(state.error?.message ?? "No one here yet", systemImage: "person.2")
                }
            }
        }
        .navigationTitle(route.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { if state == .idle { await load(more: false) } }
        .refreshable { await load(more: false) }
    }

    private var shown: [UserProfile] {
        let text = filter.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? people : people.filter { $0.nickname.localizedCaseInsensitiveContains(text) }
    }

    private func load(more: Bool) async {
        guard !state.isLoading, !more || canLoadMore else { return }
        state = .loading
        let start = more ? people.count : 0
        do {
            let page: [UserProfile]
            switch route.kind {
            case .followers:
                page = try await session.client.followers(uid: route.uid, ndcId: route.ndcId, start: start, size: Self.pageSize)
            case .following:
                page = try await session.client.following(uid: route.uid, ndcId: route.ndcId, start: start, size: Self.pageSize)
            case .chatMembers(let threadId):
                page = try await session.client.chatMembers(ndcId: route.ndcId, threadId: threadId, start: start, size: Self.pageSize)
            }
            if more {
                let known = Set(people.map(\.id))
                people += page.filter { !known.contains($0.id) }
            } else {
                people = page
            }
            canLoadMore = page.count == Self.pageSize
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }
}
