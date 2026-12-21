import AltAminoCore
import PhotosUI
import SwiftUI

/// Write or edit a post or a wiki entry: title, AltMark text with the editor bar, pictures placed
/// where the cursor is, and a preview drawn exactly like the published page. Wiki entries also
/// get their detail rows and a background colour. New writing saves itself as a draft.
struct ComposePostView: View {
    enum Target {
        /// A new blog post in a community's feed.
        case post(PostFeed)
        /// A new wiki entry; it's handed back once published.
        case wiki(ndcId: Int, onPublished: @MainActor (Post) -> Void)
        /// Changes to your own post or entry.
        case edit(PostModel)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(AminoSession.self) private var session
    let target: Target
    let communityName: String

    @State private var title = ""
    @State private var content = ""
    @State private var images: [ComposeImage] = []
    /// Edit only: pictures already on the post that stay.
    @State private var existing: [MediaItem] = []
    @State private var rows: [WikiRow] = []
    @State private var background: String?
    @State private var items: [PhotosPickerItem] = []
    @State private var mode: Mode = .write
    @State private var isPosting = false
    @State private var error: String?
    @State private var restoredDraft: Date?
    @State private var confirmClose = false
    @State private var didAppear = false
    @State private var editor = AltMarkEditorController()
    @FocusState private var titleFocused: Bool

    enum Mode: String, CaseIterable { case write = "Write", preview = "Preview" }

    init(feed: PostFeed, communityName: String) {
        self.init(target: .post(feed), communityName: communityName)
    }

    init(target: Target, communityName: String) {
        self.target = target
        self.communityName = communityName
    }

    private var ndcId: Int {
        switch target {
        case .post(let feed): feed.ndcId
        case .wiki(let ndcId, _): ndcId
        case .edit(let model): model.post.ndcId
        }
    }

    private var isWiki: Bool {
        switch target {
        case .post: false
        case .wiki: true
        case .edit(let model): model.post.isWiki
        }
    }

    private var isEditing: Bool { if case .edit = target { true } else { false } }

    /// Edits aren't kept as drafts; they start from the post itself.
    private var draftKey: String? {
        switch target {
        case .post: Drafts.post(ndcId: ndcId)
        case .wiki: Drafts.wiki(ndcId: ndcId)
        case .edit: nil
        }
    }

    private var screenTitle: String {
        switch (isEditing, isWiki) {
        case (false, false): "New Post"
        case (false, true): "New Wiki"
        case (true, false): "Edit Post"
        case (true, true): "Edit Wiki"
        }
    }

    private var currentDraft: Draft {
        var draft = Draft(title: title, text: content, imageKeys: images.map(\.image.key))
        if isWiki {
            draft.wikiProps = rows.map(\.prop)
            draft.backgroundColor = background
        }
        return draft
    }

    private var hasContent: Bool { !currentDraft.isEmpty || !WikiRow.published(rows).isEmpty }

    private var canPost: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty || !existing.isEmpty
                || (isWiki && !WikiRow.published(rows).isEmpty))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let restoredDraft { draftBanner(restoredDraft) }
                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)

                    switch mode {
                    case .write: writing
                    case .preview: preview
                    }

                    if !isEditing {
                        Text(isWiki ? "Your wiki goes on your profile in \(communityName). To get it into the community's catalog, use Submit to Catalog in its ⋯ menu."
                                    : "Posting to \(communityName)")
                            .font(.footnote)
                            .foregroundStyle(Theme.tertiaryText)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background {
                if isWiki, mode == .preview, background != nil { WikiBackground(color: background) } else { Theme.background.ignoresSafeArea() }
            }
            .safeAreaInset(edge: .bottom) { photoBar }
            .navigationTitle(screenTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasContent && draftKey != nil { confirmClose = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isPosting {
                        ProgressView()
                    } else {
                        Button(isEditing ? "Save" : "Post") { Task { await publish() } }.bold().disabled(!canPost)
                    }
                }
            }
            .confirmationDialog(isWiki ? "Keep this wiki as a draft?" : "Keep this post as a draft?", isPresented: $confirmClose, titleVisibility: .visible) {
                Button("Keep Draft") { saveDraft(); dismiss() }
                Button("Delete Draft", role: .destructive) { if let draftKey { Drafts.delete(draftKey) }; dismiss() }
            } message: {
                Text("A kept draft opens again the next time you write here.")
            }
            .onAppear(perform: start)
            .onChange(of: mode) { _, _ in endEditing() }
            .onDisappear(perform: endEditing)
            // Saves shortly after you stop typing.
            .task(id: DraftSnapshot(draft: currentDraft)) {
                guard draftKey != nil else { return }
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled && !isPosting { saveDraft() }
            }
            .onChange(of: items) { _, picked in
                guard !picked.isEmpty else { return }
                items = []
                Task { await add(picked) }
            }
            .alert(isEditing ? "Couldn't save" : "Couldn't post", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
            .interactiveDismissDisabled(isPosting)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Writing

    private var writing: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField(isWiki ? "Wiki name" : "Title", text: $title, axis: .vertical)
                .font(.system(size: 24, weight: .heavy))
                .focused($titleFocused)
                .submitLabel(.next)
                .onSubmit { editor.focus() }
            if isWiki {
                WikiDetailsEditor(rows: $rows)
                WikiBackgroundPicker(hex: $background)
                Text("About").font(.system(size: 17, weight: .heavy)).padding(.top, 4)
            }
            AltMarkEditor(text: $content,
                          placeholder: isWiki ? "Tell everyone about it. The bar above the keyboard adds styles, colours and blocks."
                                              : "What do you want to share? The bar above the keyboard adds styles, colours and blocks.",
                          controller: editor)
            if !images.isEmpty || !existing.isEmpty { imageStrip }
        }
    }

    private var imageStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(existing, id: \.self) { item in
                    let tag = item.key.map { "[IMG=\($0)]" }
                    thumbnail(placed: tag.map { content.localizedCaseInsensitiveContains($0) } ?? false) {
                        RemoteImage(url: item.url, maxPixel: 200)
                    } menu: {
                        if let tag {
                            Button { _ = editor.insertOnOwnLine(tag) } label: { Label("Place at Cursor", systemImage: "text.insert") }
                        }
                        Button(role: .destructive) { removeExisting(item) } label: { Label("Remove", systemImage: "trash") }
                    }
                }
                ForEach(images) { item in
                    let placed = content.localizedCaseInsensitiveContains(item.image.tag)
                    thumbnail(placed: placed) {
                        Image(uiImage: item.preview).resizable().scaledToFill()
                    } menu: {
                        Button { _ = editor.insertOnOwnLine(item.image.tag) } label: {
                            Label(placed ? "Place Again at Cursor" : "Place at Cursor", systemImage: "text.insert")
                        }
                        Button(role: .destructive) { remove(item) } label: { Label("Remove", systemImage: "trash") }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func thumbnail<Picture: View, Actions: View>(placed: Bool, @ViewBuilder picture: () -> Picture,
                                                          @ViewBuilder menu: () -> Actions) -> some View {
        Menu(content: menu) {
            picture()
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    Text(placed ? "In text" : "At the end")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(5)
                }
        }
    }

    // MARK: Preview

    private var preview: some View {
        let media = existing + images.map { MediaItem(type: 100, url: $0.file, key: $0.image.key) }
        let placed = RichContent.placedImageKeys(content)
        return VStack(alignment: .leading, spacing: 10) {
            Text(title.isEmpty ? "Untitled" : title)
                .font(.system(size: 24, weight: .heavy))
                .foregroundStyle(title.isEmpty ? Theme.tertiaryText : .white)
            if isWiki { WikiDetails(props: WikiRow.published(rows), keywords: []) }
            RichContent(raw: content, media: media)
            ForEach(existing.filter { !placed.contains($0.key ?? "-") }, id: \.self) { item in
                if let url = item.url { AspectImage(url: url).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
            }
            ForEach(images.filter { !placed.contains($0.image.key) }) { item in
                Image(uiImage: item.preview)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Photos

    private var pictureCount: Int { images.count + existing.count }

    private var photoBar: some View {
        HStack {
            PhotosPicker(selection: $items, maxSelectionCount: max(1, 10 - pictureCount), matching: .images) {
                Label("Add Photos", systemImage: "photo.on.rectangle.angled")
                    .font(.system(size: 15, weight: .semibold))
            }
            .disabled(pictureCount >= 10)
            Spacer()
            Text("\(pictureCount)/10").font(.footnote).foregroundStyle(Theme.tertiaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    /// New pictures go where the cursor is (or at the end when the editor isn't open).
    private func add(_ picked: [PhotosPickerItem]) async {
        for item in picked where pictureCount < 10 {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let jpeg = await Task.detached(operation: { PhotoEncoder.jpeg(from: data, maxPixel: 2048) }).value,
                  let compose = ComposeImage(PostImage(jpeg: jpeg)) else { continue }
            images.append(compose)
            if mode == .write { _ = editor.insertOnOwnLine(compose.image.tag) }
        }
    }

    private func remove(_ item: ComposeImage) {
        images.removeAll { $0.id == item.id }
        removeTag(item.image.tag)
    }

    private func removeExisting(_ item: MediaItem) {
        existing.removeAll { $0 == item }
        if let key = item.key { removeTag("[IMG=\(key)]") }
    }

    private func removeTag(_ tag: String) {
        content = content.components(separatedBy: "\n")
            .filter { $0.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(tag) != .orderedSame }
            .joined(separator: "\n")
    }

    /// Hides the keyboard and the editor bar with it.
    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: Drafts and posting

    private func draftBanner(_ date: Date) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.badge.clock").foregroundStyle(Theme.accent)
            Text("Draft from \(date.formatted(.relative(presentation: .named)))")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Button("Start Over", role: .destructive) {
                if let draftKey { Drafts.delete(draftKey) }
                withAnimation {
                    title = ""; content = ""; images = []; restoredDraft = nil
                    rows = isWiki ? WikiRow.starter : []
                    background = nil
                }
            }
            .font(.system(size: 14, weight: .semibold))
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// Fills the screen once: from the post being edited, a kept draft, or a fresh start.
    private func start() {
        guard !didAppear else { return }
        didAppear = true
        if case .edit(let model) = target {
            let post = model.post
            title = post.title
            content = post.content
            existing = post.media.filter { $0.isImage && $0.url != nil }
            rows = post.props.map { WikiRow(prop: $0) }
            background = post.backgroundColor
            return
        }
        guard let draftKey, let draft = Drafts.load(draftKey) else {
            if isWiki { rows = WikiRow.starter }
            titleFocused = true
            return
        }
        title = draft.title
        content = draft.text
        images = Drafts.images(draftKey, for: draft).compactMap(ComposeImage.init)
        rows = isWiki ? (draft.wikiProps.map { $0.map { WikiRow(prop: $0) } } ?? WikiRow.starter) : []
        background = draft.backgroundColor
        restoredDraft = draft.savedAt
    }

    private func saveDraft() {
        guard let draftKey else { return }
        Drafts.save(currentDraft, images: images.map(\.image), key: draftKey)
    }

    private func publish() async {
        isPosting = true
        defer { isPosting = false }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let style = WikiStyle(props: WikiRow.published(rows), backgroundColor: background)
        do {
            switch target {
            case .post(let feed):
                try await feed.publish(title: title, content: content, images: images.map(\.image))
            case .wiki(let ndcId, let onPublished):
                let entry = try await session.client.createWiki(ndcId: ndcId, title: title, content: content,
                                                               images: images.map(\.image), style: style)
                onPublished(entry)
            case .edit(let model):
                try await model.edit(title: title, content: content, keeping: existing, images: images.map(\.image),
                                     wiki: isWiki ? style : nil)
            }
            if let draftKey { Drafts.delete(draftKey) }
            dismiss()
        } catch {
            self.error = AminoError.wrap(error).message
        }
    }
}

private struct DraftSnapshot: Equatable {
    let draft: Draft

    static func == (a: Self, b: Self) -> Bool {
        a.draft.title == b.draft.title && a.draft.text == b.draft.text && a.draft.imageKeys == b.draft.imageKeys
            && a.draft.wikiProps == b.draft.wikiProps && a.draft.backgroundColor == b.draft.backgroundColor
    }
}

/// A picked picture: what's uploaded, a thumbnail, and a local file the preview can load.
struct ComposeImage: Identifiable {
    let image: PostImage
    let preview: UIImage
    let file: URL

    var id: String { image.key }

    init?(_ image: PostImage) {
        guard let preview = UIImage(data: image.jpeg) else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("compose", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(image.key + ".jpg")
        guard (try? image.jpeg.write(to: file, options: .atomic)) != nil else { return nil }
        self.image = image
        self.preview = preview
        self.file = file
    }
}
