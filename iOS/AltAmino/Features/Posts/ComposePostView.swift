import AltAminoCore
import PhotosUI
import SwiftUI

/// Write a post: title, text and up to 10 pictures.
struct ComposePostView: View {
    @Environment(\.dismiss) private var dismiss
    let feed: PostFeed
    let communityName: String

    @State private var title = ""
    @State private var content = ""
    @State private var items: [PhotosPickerItem] = []
    @State private var images: [(preview: UIImage, jpeg: Data)] = []
    @State private var isPosting = false
    @State private var error: String?
    @FocusState private var focus: Field?

    enum Field { case title, content }

    private var canPost: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TextField("Title", text: $title, axis: .vertical)
                        .font(.system(size: 24, weight: .heavy))
                        .focused($focus, equals: .title)
                        .submitLabel(.next)
                    TextField("What do you want to share?", text: $content, axis: .vertical)
                        .font(.system(size: 17))
                        .lineLimit(6...)
                        .focused($focus, equals: .content)
                    if !images.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(Array(images.enumerated()), id: \.offset) { index, image in
                                    Image(uiImage: image.preview)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 96, height: 96)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay(alignment: .topTrailing) {
                                            Button { images.remove(at: index) } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .symbolRenderingMode(.palette)
                                                    .foregroundStyle(.white, .black.opacity(0.6))
                                                    .font(.title3)
                                            }
                                            .buttonStyle(.plain)
                                            .padding(4)
                                        }
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                    Text("Posting to \(communityName)")
                        .font(.footnote)
                        .foregroundStyle(Theme.tertiaryText)
                }
                .padding(16)
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    PhotosPicker(selection: $items, maxSelectionCount: 10, matching: .images) {
                        Label("Photos", systemImage: "photo.on.rectangle.angled")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    Spacer()
                    Text("\(images.count)/10").font(.footnote).foregroundStyle(Theme.tertiaryText)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
            }
            .navigationTitle("New Post")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isPosting {
                        ProgressView()
                    } else {
                        Button("Post") { Task { await publish() } }.bold().disabled(!canPost)
                    }
                }
            }
            .onAppear { focus = .title }
            .onChange(of: items) { _, picked in
                guard !picked.isEmpty else { return }
                items = []
                Task {
                    for item in picked where images.count < 10 {
                        guard let data = try? await item.loadTransferable(type: Data.self),
                              let jpeg = await Task.detached(operation: { PhotoEncoder.jpeg(from: data, maxPixel: 2048) }).value,
                              let preview = UIImage(data: jpeg) else { continue }
                        images.append((preview, jpeg))
                    }
                }
            }
            .alert("Couldn't post", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
            .interactiveDismissDisabled(isPosting || !content.isEmpty || !images.isEmpty)
        }
        .preferredColorScheme(.dark)
    }

    private func publish() async {
        isPosting = true
        defer { isPosting = false }
        do {
            try await feed.publish(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                   content: content.trimmingCharacters(in: .whitespacesAndNewlines),
                                   images: images.map(\.jpeg))
            dismiss()
        } catch {
            self.error = AminoError.wrap(error).message
        }
    }
}
