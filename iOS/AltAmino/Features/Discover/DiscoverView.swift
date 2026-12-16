import AltAminoCore
import SwiftUI

/// Find communities: suggestions, or search results while typing.
struct DiscoverView: View {
    @Environment(AminoSession.self) private var session
    @Environment(ChatInbox.self) private var inbox
    @State private var query = ""
    @State private var suggested: [Community] = []
    @State private var liveNow: [LiveNowChat] = []
    @State private var results: [Community] = []
    @State private var isSearching = false
    @State private var loadError: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
                    TextField("Search communities", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 42)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 16)

                if query.isEmpty { LiveNowSection(chats: liveNow) }

                Text(query.isEmpty ? "Suggested for you" : "Results")
                    .font(.system(size: 22, weight: .heavy))
                    .padding(.horizontal, 16)

                let shown = query.isEmpty ? suggested : results
                if shown.isEmpty {
                    Group {
                        if isSearching || (query.isEmpty && suggested.isEmpty && loadError == nil) {
                            ProgressView()
                        } else if let loadError {
                            Text(loadError).foregroundStyle(Theme.secondaryText)
                        } else {
                            Text("No communities found").foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(shown) { community in
                            NavigationLink(value: CommunityRoute(community: community)) {
                                VStack(spacing: 6) {
                                    CommunityCard(community: community, unread: 0)
                                    Text("\(community.membersCount.formatted(.number.notation(.compactName))) members")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Theme.secondaryText)
                                }
                                .overlay(alignment: .topTrailing) {
                                    if inbox.isJoined(community.ndcId) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, Theme.accent)
                                            .font(.system(size: 20))
                                            .offset(x: 5, y: -5)
                                    }
                                }
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .top, spacing: 8) {
            HomeHeader().padding(.vertical, 6).background(.bar)
        }
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .task { await loadSuggested() }
        .task { await loadLiveNow() }
        .refreshable {
            async let live: Void = loadLiveNow()
            await loadSuggested(force: true)
            await live
        }
        .task(id: query) {
            let text = query.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { results = []; isSearching = false; return }
            isSearching = true
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let found = (try? await session.client.searchCommunities(text)) ?? []
            guard !Task.isCancelled else { return }
            results = found
            isSearching = false
        }
    }

    private func loadLiveNow() async {
        if let chats = try? await session.client.liveNow(size: 20) {
            session.lives.note(chats.map(\.thread))
            liveNow = chats
        }
    }

    private func loadSuggested(force: Bool = false) async {
        guard suggested.isEmpty || force else { return }
        do {
            suggested = try await session.client.suggestedCommunities()
            loadError = nil
        } catch {
            loadError = AminoError.wrap(error).message
        }
    }
}
