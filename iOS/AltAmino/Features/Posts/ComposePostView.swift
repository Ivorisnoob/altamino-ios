import AltAminoCore
import PhotosUI
import SwiftUI

/// Write a post: title, AltMark text with the editor bar, pictures placed where the cursor is,
/// and a preview drawn exactly like the published post. The draft saves itself as you type.
struct ComposePostView: View {
    @Environment(\.dismiss) private var dismiss
    let feed: PostFeed
    let communityName: String

    @State private var title = ""
    @State private var content = ""
    @State private var images: [ComposeImage] = []
    @State private var items: [PhotosPickerItem] = []
    @State private var mode: Mode = .write
    @State private var isPosting = false
    @State private var error: String?
    @State private var restoredDraft: Date?
    @State private var confirmClose = false
    @State private var editor = AltMarkEditorController()
    @FocusState private var titleFocused: Bool

    enum Mode: String, CaseIterable { case write = "Write", preview = "Preview" }

    private var draftKey: String { Drafts.post(ndcId: feed.ndcId) }
    private var hasContent: Bool { !Draft(title: title, text: content, imageKeys: images.map(\.image.key)).isEmpty }

    private var canPost: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty)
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

                    Text("Posting to \(communityName)")
                        .font(.footnote)
                        .foregroundStyle(Theme.tertiaryText)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) { photoBar }
            .navigationTitle("New Post")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasContent { confirmClose = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isPosting {
                        ProgressView()
                    } else {
                        Button("Post") { Task { await publish() } }.bold().disabled(!canPost)
                    }
                }
            }
            .confirmationDialog("Keep this post as a draft?", isPresented: $confirmClose, titleVisibility: .visible) {
                Button("Keep Draft") { saveDraft(); dismiss() }
                Button("Delete Draft", role: .destructive) { Drafts.delete(draftKey); dismiss() }
            } message: {
                Text("A kept draft opens again the next time you write a post here.")
            }
            .onAppear(perform: restoreDraft)
            .onChange(of: mode) { _, _ in endEditing() }
            .onDisappear(perform: endEditing)
            // Saves shortly after you stop typing.
            .task(id: DraftSnapshot(title: title, content: content, keys: images.map(\.image.key))) {
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled && !isPosting { saveDraft() }
            }
            .onChange(of: items) { _, picked in
                guard !picked.isEmpty else { return }
                items = []
                Task { await add(picked) }
            }
            .alert("Couldn't post", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
            .interactiveDismissDisabled(isPosting)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Writing

    private var writing: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Title", text: $title, axis: .vertical)
                .font(.system(size: 24, weight: .heavy))
                .focused($titleFocused)
                .submitLabel(.next)
                .onSubmit { editor.focus() }
            AltMarkEditor(text: $content, placeholder: "What do you want to share? The bar above the keyboard adds styles, colours and blocks.",
                          controller: editor)
            if !images.isEmpty { imageStrip }
        }
    }

    private var imageStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(images) { item in
                    let placed = content.localizedCaseInsensitiveContains(item.image.tag)
                    Menu {
                        Button { _ = editor.insertOnOwnLine(item.image.tag) } label: {
                            Label(placed ? "Place Again at Cursor" : "Place at Cursor", systemImage: "text.insert")
                        }
                        Button(role: .destructive) { remove(item) } label: { Label("Remove", systemImage: "trash") }
                    } label: {
                        Image(uiImage: item.preview)
                            .resizable()
                            .scaledToFill()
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
            }
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Preview

    private var preview: some View {
        let media = images.map { MediaItem(type: 100, url: $0.file, key: $0.image.key) }
        let placed = RichContent.placedImageKeys(content)
        return VStack(alignment: .leading, spacing: 10) {
            Text(title.isEmpty ? "Untitled" : title)
                .font(.system(size: 24, weight: .heavy))
                .foregroundStyle(title.isEmpty ? Theme.tertiaryText : .white)
            RichContent(raw: content, media: media)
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

    private var photoBar: some View {
        HStack {
            PhotosPicker(selection: $items, maxSelectionCount: max(1, 10 - images.count), matching: .images) {
                Label("Add Photos", systemImage: "photo.on.rectangle.angled")
                    .font(.system(size: 15, weight: .semibold))
            }
            .disabled(images.count >= 10)
            Spacer()
            Text("\(images.count)/10").font(.footnote).foregroundStyle(Theme.tertiaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    /// New pictures go where the cursor is (or at the end when the editor isn't open).
    private func add(_ picked: [PhotosPickerItem]) async {
        for item in picked where images.count < 10 {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let jpeg = await Task.detached(operation: { PhotoEncoder.jpeg(from: data, maxPixel: 2048) }).value,
                  let compose = ComposeImage(PostImage(jpeg: jpeg)) else { continue }
            images.append(compose)
            if mode == .write { _ = editor.insertOnOwnLine(compose.image.tag) }
        }
    }

    private func remove(_ item: ComposeImage) {
        images.removeAll { $0.id == item.id }
        let tag = item.image.tag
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
                Drafts.delete(draftKey)
                withAnimation { title = ""; content = ""; images = []; restoredDraft = nil }
            }
            .font(.system(size: 14, weight: .semibold))
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func restoreDraft() {
        guard title.isEmpty, content.isEmpty, let draft = Drafts.load(draftKey) else {
            titleFocused = true
            return
        }
        title = draft.title
        content = draft.text
        images = Drafts.images(draftKey, for: draft).compactMap(ComposeImage.init)
        restoredDraft = draft.savedAt
    }

    private func saveDraft() {
        Drafts.save(Draft(title: title, text: content), images: images.map(\.image), key: draftKey)
    }

    private func publish() async {
        isPosting = true
        defer { isPosting = false }
        do {
            try await feed.publish(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                   content: content.trimmingCharacters(in: .whitespacesAndNewlines),
                                   images: images.map(\.image))
            Drafts.delete(draftKey)
            dismiss()
        } catch {
            self.error = AminoError.wrap(error).message
        }
    }
}

private struct DraftSnapshot: Equatable {
    let title: String
    let content: String
    let keys: [String]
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
