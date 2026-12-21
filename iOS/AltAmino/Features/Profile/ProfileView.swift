import AltAminoCore
import SwiftUI

struct ProfileRoute: Hashable {
    let uid: String
    let ndcId: Int
    var preview: UserProfile?

    init(uid: String, ndcId: Int, preview: UserProfile? = nil) {
        self.uid = uid
        self.ndcId = ndcId
        self.preview = preview
    }

    init(_ user: UserProfile) { self.init(uid: user.uid, ndcId: user.ndcId, preview: user) }

    static func == (a: Self, b: Self) -> Bool { a.uid == b.uid && a.ndcId == b.ndcId }
    func hash(into h: inout Hasher) { h.combine(uid); h.combine(ndcId) }
}

struct ProfileView: View {
    @Environment(AminoSession.self) private var session
    let route: ProfileRoute
    @State private var model: ProfileModel?

    var body: some View {
        Group {
            if let model { ProfileContent(model: model) } else { Theme.background }
        }
        .onAppear {
            if model == nil {
                model = ProfileModel(session: session, uid: route.uid, ndcId: route.ndcId, preview: route.preview)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct ProfileContent: View {
    @Environment(AminoSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let model: ProfileModel

    @Environment(\.navigator) private var navigator
    @State private var isOpeningChat = false
    @State private var draft = ""
    @State private var isPosting = false
    @State private var confirmSignOut = false
    @State private var followTick = 0
    @State private var editing = false
    @State private var confirmBlock = false
    @State private var reporting = false
    @State private var sharing: URL?
    @State private var copiedTick = 0
    @State private var writingWiki = false
    @FocusState private var composing: Bool

    private var profile: UserProfile? { model.profile }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                stats
                    .padding(.top, 18)
                about
                    .padding(.horizontal, 16)
                    .padding(.top, 18)
                if !model.wikis.isEmpty || (model.isMe && model.ndcId > 0) {
                    wikis.padding(.top, 22)
                }
                wall
                    .padding(.top, 22)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background { backdrop }
        .overlay(alignment: .top) {
            if let effect = profile?.profileEffect, effect.animationURL == nil {
                ProfileEffectView(effectId: effect.effectId)
                    .frame(height: 520)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $editing) { EditProfileView(model: model) }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .refreshable { await model.load() }
        .task { if model.state == .idle { await model.load() } }
        .sensoryFeedback(.impact(weight: .medium), trigger: followTick)
        .alert("Something went wrong", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError?.message ?? "")
        }
        .confirmationDialog("Sign out of AltAmino?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await session.signOut() } }
        }
        .confirmationDialog(model.isBlocked ? "Unblock \(name)?" : "Block \(name)?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button(model.isBlocked ? "Unblock" : "Block", role: model.isBlocked ? nil : .destructive) {
                Task { await model.toggleBlock() }
            }
        } message: {
            Text(model.isBlocked ? "They'll be able to message you and see your posts again."
                                 : "They won't be able to message you or follow you. They aren't told.")
        }
        .sheet(isPresented: $reporting) {
            ReportSheet(name: name) { reason, details in await model.report(reason, details: details) }
        }
        .sheet(item: $sharing) { url in
            ShareSheet(items: [url]).presentationDetents([.medium, .large]).ignoresSafeArea()
        }
        .sensoryFeedback(.success, trigger: copiedTick)
    }

    private var name: String { profile?.nickname ?? "this member" }

    // MARK: Menu

    @ViewBuilder private var menuItems: some View {
        Section {
            Button {
                Task { sharing = await model.shareLink() }
            } label: { Label("Share Profile", systemImage: "square.and.arrow.up") }
            Button {
                Task {
                    if let url = await model.shareLink() {
                        UIPasteboard.general.url = url
                        copiedTick += 1
                    }
                }
            } label: { Label("Copy Link", systemImage: "link") }
            if let aminoId = profile?.aminoId, !aminoId.isEmpty {
                Button {
                    UIPasteboard.general.string = aminoId
                    copiedTick += 1
                } label: { Label("Copy Amino ID", systemImage: "doc.on.doc") }
            }
        }
        if model.isMe {
            Section {
                Button { navigator.push(SettingsRoute()) } label: { Label("Settings", systemImage: "gearshape") }
                Button(role: .destructive) { confirmSignOut = true } label: { Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") }
            }
        } else {
            Section {
                Button { reporting = true } label: { Label("Report", systemImage: "exclamationmark.bubble") }
                Button(role: model.isBlocked ? nil : .destructive) { confirmBlock = true } label: {
                    Label(model.isBlocked ? "Unblock" : "Block", systemImage: model.isBlocked ? "hand.raised.slash" : "hand.raised")
                }
            }
        }
    }

    // MARK: Background and header

    /// The profile background, or a blurred copy of the avatar, washed out towards the content.
    private var backdrop: some View {
        ZStack(alignment: .top) {
            Theme.background
            Group {
                if let background = profile?.background {
                    RemoteImage(url: background, maxPixel: 1400)
                } else {
                    RemoteImage(url: profile?.icon, maxPixel: 200)
                        .blur(radius: 40)
                        .scaleEffect(1.4)
                        .opacity(0.8)
                }
            }
            .frame(height: 460)
            .clipped()
            .overlay(LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.45), Theme.background],
                                    startPoint: .top, endPoint: .bottom))
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .bold))
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            if profile?.isOnline == true {
                HStack(spacing: 5) {
                    Circle().fill(Color(hex: "#3BD16F")).frame(width: 8, height: 8)
                    Text("Online").font(.system(size: 13, weight: .bold))
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(.black.opacity(0.3), in: Capsule())
            }
            Spacer()
            Menu {
                menuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .foregroundStyle(.white)
        .readableOnImages()
        .padding(.leading, 4)
        .padding(.trailing, 8)
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 10) {
            Avatar(user: profile, size: 96)
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)

            HStack(spacing: 6) {
                NameText(user: profile, font: .system(size: 24, weight: .heavy))
                if profile?.isVerified == true {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.white, Theme.accent)
                }
            }
            .readableOnImages()
            .padding(.horizontal, 24)

            if let profile, profile.ndcId != 0 {
                LevelBadge(level: profile.level, size: 12)
            }

            if let titles = profile?.titles, !titles.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(titles, id: \.self) { title in
                        Text(title.title)
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 9)
                            .frame(height: 22)
                            .background((title.color.map { Color(hex: $0) } ?? Theme.surfaceRaised).opacity(0.9), in: Capsule())
                    }
                }
                .padding(.horizontal, 32)
            }

            if model.isMe {
                Button { editing = true } label: {
                    Label("Edit Profile", systemImage: "pencil")
                        .font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 18)
                        .frame(height: 36)
                        .overlay(Capsule().strokeBorder(Theme.accent, lineWidth: 1.5))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(PressableStyle())
                .padding(.top, 6)
            } else {
                actions.padding(.top, 6)
            }
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
    }

    private var actions: some View {
        let following = profile?.isFollowing == true
        return HStack(spacing: 10) {
            Button {
                followTick += 1
                Task { await model.toggleFollow() }
            } label: {
                Label(following ? "Following" : "Follow", systemImage: following ? "checkmark" : "plus")
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(following ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(Theme.accent),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(following ? .white : .black)
            }
            .buttonStyle(PressableStyle())
            .disabled(profile == nil)
            .animation(.snappy, value: following)

            Button {
                guard !isOpeningChat else { return }
                isOpeningChat = true
                Task {
                    if let thread = await model.privateChat() { navigator.push(ChatRoute(thread)) }
                    isOpeningChat = false
                }
            } label: {
                ZStack {
                    Label("Chat", systemImage: "bubble.left.fill").opacity(isOpeningChat ? 0 : 1)
                    if isOpeningChat { ProgressView().tint(.white) }
                }
                .font(.system(size: 15, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressableStyle())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
    }

    // MARK: Stats and about

    private var stats: some View {
        VStack(spacing: 12) {
            if let streak = profile?.checkInStreak, streak > 0 {
                Label("\(streak) Day Streak", systemImage: "trophy.fill")
                    .font(.system(size: 13, weight: .heavy))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(LinearGradient(colors: [Color(hex: "#FF9A3D"), Color(hex: "#FF6A2B")], startPoint: .leading, endPoint: .trailing), in: Capsule())
            }
            HStack(spacing: 0) {
                stat(profile?.reputation, "Reputation")
                NavigationLink(value: PeopleRoute(kind: .following, uid: model.uid, ndcId: model.ndcId)) {
                    stat(profile?.followingCount, "Following")
                }
                .buttonStyle(.plain)
                NavigationLink(value: PeopleRoute(kind: .followers, uid: model.uid, ndcId: model.ndcId)) {
                    stat(profile?.followersCount, "Followers")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
    }

    private func stat(_ value: Int?, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value.map { $0.formatted(.number.notation(.compactName)) } ?? "–")
                .font(.system(size: 22, weight: .heavy))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: value)
    }

    @ViewBuilder private var about: some View {
        let bio = profile?.bio.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let since = profile?.createdTime.flatMap { $0 > .distantPast ? $0 : nil }
        if !bio.isEmpty || since != nil {
            VStack(alignment: .leading, spacing: 8) {
                if let since {
                    let days = max(1, Calendar.current.dateComponents([.day], from: since, to: .now).day ?? 0)
                    Text("Member since \(since.formatted(.dateTime.month(.wide).day().year())) (\(days) day\(days == 1 ? "" : "s"))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                if !bio.isEmpty {
                    Collapsible(limit: 220) {
                        // Bios place pictures from the profile's gallery with [IMG=key].
                        RichContent(raw: bio, media: profile?.media ?? [], size: 15)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: Wikis

    private var wikis: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Wikis (\(model.wikis.count))")
                    .font(.system(size: 18, weight: .heavy))
                Spacer()
                if model.isMe {
                    Button { writingWiki = true } label: {
                        Label("New Entry", systemImage: "plus").font(.system(size: 14, weight: .semibold))
                    }
                }
            }
            .padding(.horizontal, 16)
            if model.wikis.isEmpty {
                Text("Entries you write or save show up here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 16)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(model.wikis) { entry in
                        NavigationLink(value: PostRoute(post: entry)) { WikiCard(entry: entry).frame(width: 130) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                // Saved entries can come off your Wikis; your own stay until deleted.
                                if model.isMe, entry.author?.uid != model.uid {
                                    Button(role: .destructive) { Task { await model.removeSavedWiki(entry) } } label: {
                                        Label("Remove from My Wikis", systemImage: "star.slash")
                                    }
                                }
                            }
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $writingWiki) {
            ComposePostView(target: .wiki(ndcId: model.ndcId, onPublished: { entry in
                Task { await model.reloadWikis() }
                navigator.push(PostRoute(post: entry))
            }), communityName: "this community")
        }
    }

    // MARK: Wall

    private var wall: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Wall").font(.system(size: 20, weight: .heavy))
                if let count = profile?.wallCount, count > 0 {
                    Text("\(count)").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            composer
                .padding(.horizontal, 16)
                .padding(.bottom, 6)

            LazyVStack(spacing: 0) {
                ForEach(model.wall) { comment in
                    WallCommentRow(comment: comment, ndcId: model.ndcId, isProfileOwner: comment.author?.uid == model.uid) {
                        Task { await model.toggleLike(comment) }
                    }
                    .onAppear {
                        if comment.id == model.wall.last?.id { Task { await model.loadMoreWall() } }
                    }
                    Divider().overlay(.white.opacity(0.06)).padding(.leading, 64)
                }
            }

            if model.wall.isEmpty {
                Group {
                    if model.wallState.isLoading || model.wallState == .idle {
                        ProgressView()
                    } else if let error = model.wallState.error {
                        Text(error.message).foregroundStyle(Theme.secondaryText)
                    } else {
                        Text("No comments yet. Be the first!").foregroundStyle(Theme.secondaryText)
                    }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            Avatar(user: session.me, size: 32)
            TextField("Write on the wall…", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($composing)
                .font(.system(size: 15))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    isPosting = true
                    Task {
                        if await model.post(draft) { draft = ""; composing = false }
                        isPosting = false
                    }
                } label: {
                    ZStack {
                        Image(systemName: "arrow.up").opacity(isPosting ? 0 : 1)
                        if isPosting { ProgressView().controlSize(.small).tint(.white) }
                    }
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(Theme.ownBubble, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isPosting)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: draft.isEmpty)
    }
}

struct WallCommentRow: View {
    let comment: Comment
    let ndcId: Int
    let isProfileOwner: Bool
    var canLike = true
    let onLike: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let author = comment.author {
                NavigationLink(value: ProfileRoute(author)) { Avatar(user: author, size: 40) }
                    .buttonStyle(.plain)
            } else {
                Avatar(url: nil, size: 40)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    NameText(user: comment.author, fallback: "Member", font: .system(size: 14, weight: .bold))
                    if let level = comment.author?.level, ndcId != 0, level > 0 { LevelBadge(level: level) }
                    if isProfileOwner {
                        Text("Author")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                }
                if !comment.content.isEmpty {
                    MarkText(raw: comment.content, size: 15, selectable: true)
                }
                if let image = comment.media.first?.url {
                    RemoteImage(url: image, maxPixel: 600)
                        .frame(maxWidth: 220, maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                HStack(spacing: 16) {
                    Text(TimeText.relative(comment.createdTime))
                        .foregroundStyle(Theme.tertiaryText)
                    if canLike {
                    Button(action: onLike) {
                        HStack(spacing: 4) {
                            Image(systemName: comment.isLiked ? "heart.fill" : "heart")
                                .foregroundStyle(comment.isLiked ? Theme.unreadRed : Theme.secondaryText)
                                .symbolEffect(.bounce, value: comment.isLiked)
                            if comment.votes > 0 { Text("\(comment.votes)").monospacedDigit() }
                        }
                        .foregroundStyle(Theme.secondaryText)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: comment.isLiked)
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// Lays children out in rows, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var alignment: HorizontalAlignment = .center

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: alignment == .center ? (proposal.width ?? width) : width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x: CGFloat
            switch alignment {
            case .leading: x = bounds.minX
            case .trailing: x = bounds.maxX - row.width
            default: x = bounds.midX - row.width / 2
            }
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let isFirst = rows[rows.count - 1].indices.isEmpty
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += isFirst ? size.width : size.width + spacing
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}
