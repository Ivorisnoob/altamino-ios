import AltAminoCore
import PhotosUI
import SwiftUI

/// Your stickers, opened from the sticker panel: My Stickers and the packs you made, and making
/// a new pack. Packs are made inside a community; leaders can share one with every member.
struct StickerPacksSheet: View {
    let library: StickerLibrary

    @Environment(AminoSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var studio: StickerStudio?
    @State private var creating = false
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let studio { list(studio) } else { Theme.background }
            }
            .background(Theme.background)
            .navigationTitle("Your Stickers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .navigationDestination(for: String.self) { id in
                if let studio { StickerPackEditor(studio: studio, collectionId: id) }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .onAppear { if studio == nil { studio = StickerStudio(session: session, library: library) } }
    }

    private func list(_ studio: StickerStudio) -> some View {
        List {
            if let mine = library.myStickers {
                Section {
                    NavigationLink(value: mine.collectionId) { PackRow(pack: mine, status: "Only you") }
                } footer: {
                    Text("Hold a sticker or photo in a chat to save it here, or add your own pictures.")
                }
            }
            Section {
                if studio.canCreate {
                    Button { creating = true } label: {
                        Label("Make a Sticker Pack", systemImage: "plus.square.on.square")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Theme.accent)
                    }
                }
                ForEach(studio.packs) { pack in
                    NavigationLink(value: pack.collectionId) {
                        PackRow(pack: pack, status: status(of: pack, in: studio))
                    }
                }
                if studio.packs.isEmpty {
                    switch studio.state {
                    case .failed(let error): Text(error.message).foregroundStyle(Theme.secondaryText)
                    case .loaded: EmptyView()
                    default: HStack { Spacer(); ProgressView(); Spacer() }
                    }
                }
            } header: {
                Text("Packs You Made")
            } footer: {
                Text(studio.canCreate
                     ? "A pack you make is yours to use straight away. Ask the leaders to share it and every member can add it."
                     : "Sticker packs are made inside a community: open a community chat to make one.")
            }
        }
        .scrollContentBackground(.hidden)
        .task { await studio.load() }
        .refreshable { await studio.load() }
        .sheet(isPresented: $creating) {
            CreateStickerPackView(studio: studio) { made in path.append(made.collectionId) }
        }
    }

    private func status(of pack: StickerCollection, in studio: StickerStudio) -> String {
        if pack.isShared { return "Shared with the community" }
        if studio.shareRequested.contains(pack.collectionId) { return "Waiting for approval" }
        return pack.ndcId == studio.ndcId ? "Only you" : "Only you · another community"
    }
}

private struct PackRow: View {
    let pack: StickerCollection
    let status: String

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if pack.isMyStickers {
                    Image(systemName: "star.fill").font(.system(size: 24)).foregroundStyle(Color(hex: "#FFD25A"))
                } else {
                    RemoteImage(url: pack.icon ?? pack.stickers.first?.smallIcon, maxPixel: 120, mode: .fit)
                }
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(pack.name.isEmpty ? "Stickers" : pack.name).font(.system(size: 16, weight: .bold)).lineLimit(1)
                Text("\(pack.stickers.count) stickers · \(status)")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

/// One pack you made (or My Stickers): add and remove stickers, pick the icon, rename, share
/// with the community, delete.
struct StickerPackEditor: View {
    let studio: StickerStudio
    let collectionId: String

    @Environment(\.dismiss) private var dismiss
    @State private var adding: [PhotosPickerItem] = []
    @State private var isSelecting = false
    @State private var selection: Set<String> = []
    @State private var isBusy = false
    @State private var error: String?
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false
    @State private var confirmRemove = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    private var pack: StickerCollection? {
        if studio.library.myStickers?.collectionId == collectionId { return studio.library.myStickers }
        return studio.pack(collectionId)
    }

    var body: some View {
        Group {
            if let pack { content(pack) } else { ContentUnavailableView("Pack not found", systemImage: "face.dashed") }
        }
        .background(Theme.background)
        .navigationTitle(pack?.isMyStickers == true ? "My Stickers" : "Sticker Pack")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let pack, !pack.stickers.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(isSelecting ? "Cancel" : "Select") {
                        isSelecting.toggle()
                        selection = []
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting { removeBar }
        }
        .overlay {
            if let progress = studio.progress {
                ProgressCard(text: "Uploading \(progress.done) of \(progress.total)…")
            } else if isBusy {
                ProgressCard(text: "Saving…")
            }
        }
        .animation(.snappy, value: studio.progress)
        .animation(.snappy, value: isSelecting)
        .onChange(of: adding) { _, items in
            guard !items.isEmpty, let pack else { return }
            adding = []
            Task { await add(items, to: pack) }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
        .alert("Rename Pack", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { if let pack { run { try await studio.rename(pack, to: newName.trimmingCharacters(in: .whitespaces), summary: pack.summary) } } }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this pack?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Pack", role: .destructive) {
                if let pack { run { try await studio.delete(pack); dismiss() } }
            }
        } message: {
            Text("It's removed for everyone who added it.")
        }
        .confirmationDialog("Remove \(selection.count) stickers?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                guard let pack else { return }
                let ids = selection
                run {
                    try await studio.remove(ids, from: pack)
                    isSelecting = false
                    selection = []
                }
            }
        }
    }

    private func content(_ pack: StickerCollection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(pack)
                if !pack.isMyStickers { actions(pack) }
                LazyVGrid(columns: columns, spacing: 10) {
                    if !isSelecting {
                        AddStickerTile(selection: $adding, limit: min(30, StickerStudio.maxStickers - pack.stickers.count))
                            .disabled(studio.progress != nil || isBusy)
                    }
                    ForEach(pack.stickers) { sticker in
                        cell(sticker, in: pack)
                    }
                }
                if pack.isShared {
                    Text("Changing a shared pack takes it off the community until a leader approves it again.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                }
                if !pack.isMyStickers {
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Text("Delete Pack").font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity).frame(height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.unreadRed)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 12)
                }
            }
            .padding(16)
        }
    }

    private func header(_ pack: StickerCollection) -> some View {
        HStack(spacing: 14) {
            Group {
                if pack.isMyStickers {
                    Image(systemName: "star.fill").font(.system(size: 40)).foregroundStyle(Color(hex: "#FFD25A"))
                } else {
                    RemoteImage(url: pack.icon ?? pack.stickers.first?.icon, maxPixel: 200, mode: .fit)
                }
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(pack.name.isEmpty ? "Stickers" : pack.name).font(.system(size: 20, weight: .heavy)).lineLimit(2)
                Text("\(pack.stickers.count) of \(StickerStudio.maxStickers) stickers")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            if !pack.isMyStickers {
                Button { newName = pack.name; renaming = true } label: {
                    Image(systemName: "pencil").font(.system(size: 16, weight: .bold)).frame(width: 36, height: 36)
                        .background(.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rename")
            }
        }
    }

    @ViewBuilder private func actions(_ pack: StickerCollection) -> some View {
        let requested = studio.shareRequested.contains(pack.collectionId)
        if pack.ndcId != 0 {
            HStack(spacing: 8) {
                Image(systemName: pack.isShared ? "person.3.fill" : requested ? "hourglass" : "lock.fill")
                Text(pack.isShared ? "Shared with the community" : requested ? "Waiting for a leader to approve" : "Only you can use it")
                Spacer(minLength: 0)
                if !pack.isShared && !requested {
                    Button("Ask to Share") { run { try await studio.requestShare(pack) } }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Theme.accent, in: Capsule())
                        .buttonStyle(.plain)
                        .disabled(pack.stickers.isEmpty)
                }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(pack.isShared ? Theme.accent : .white.opacity(0.8))
            .padding(12)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func cell(_ sticker: Sticker, in pack: StickerCollection) -> some View {
        let isSelected = selection.contains(sticker.stickerId)
        let isIcon = !pack.isMyStickers && pack.icon != nil && (sticker.icon == pack.icon || sticker.smallIcon == pack.icon)
        return StickerCell(sticker: sticker)
            .padding(6)
            .background(.white.opacity(isSelected ? 0.16 : 0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(isSelected ? Theme.accent : .white.opacity(0.6))
                        .padding(4)
                } else if isIcon {
                    Image(systemName: "star.circle.fill").font(.system(size: 16)).foregroundStyle(Color(hex: "#FFD25A")).padding(4)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard isSelecting else { return }
                if isSelected { selection.remove(sticker.stickerId) } else { selection.insert(sticker.stickerId) }
            }
            .contextMenu {
                if !isSelecting {
                    if !pack.isMyStickers && !isIcon {
                        Button { run { try await studio.makeIcon(sticker, of: pack) } } label: { Label("Use as Pack Icon", systemImage: "star") }
                    }
                    Button(role: .destructive) { run { try await studio.remove([sticker.stickerId], from: pack) } } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .sensoryFeedback(.selection, trigger: isSelected)
    }

    private var removeBar: some View {
        Button(role: .destructive) { confirmRemove = true } label: {
            Text(selection.isEmpty ? "Select Stickers" : "Remove \(selection.count)")
                .font(.system(size: 16, weight: .bold))
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .foregroundStyle(selection.isEmpty ? .white.opacity(0.4) : .white)
                .background(selection.isEmpty ? Color.white.opacity(0.08) : Theme.unreadRed, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(selection.isEmpty)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func add(_ items: [PhotosPickerItem], to pack: StickerCollection) async {
        isBusy = true
        let pictures = await StickerEncoder.pictures(from: items)
        isBusy = false
        guard !pictures.isEmpty else { return error = "Couldn't read those pictures." }
        do { try await studio.add(pictures.map(\.picture), to: pack) } catch { self.error = StickerError.editing(error) }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task {
            isBusy = true
            defer { isBusy = false }
            do { try await work() } catch { self.error = StickerError.editing(error) }
        }
    }
}

/// Making a pack: a name, an optional description and up to 100 pictures; the starred one is
/// the pack's icon.
struct CreateStickerPackView: View {
    let studio: StickerStudio
    let onCreated: (StickerCollection) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var summary = ""
    @State private var pictures: [PickedSticker] = []
    @State private var iconId: UUID?
    @State private var picking: [PhotosPickerItem] = []
    @State private var isReading = false
    @State private var isCreating = false
    @State private var error: String?
    @FocusState private var nameFocused: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canCreate: Bool { !trimmedName.isEmpty && !pictures.isEmpty && !isCreating && !isReading }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(spacing: 0) {
                        TextField("Pack name", text: $name)
                            .font(.system(size: 17, weight: .semibold))
                            .focused($nameFocused)
                            .submitLabel(.next)
                            .padding(14)
                            .onChange(of: name) { _, new in if new.count > 40 { name = String(new.prefix(40)) } }
                        Divider().overlay(.white.opacity(0.08))
                        TextField("Description (optional)", text: $summary, axis: .vertical)
                            .lineLimit(1...3)
                            .font(.system(size: 15))
                            .padding(14)
                    }
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    HStack {
                        Text("Stickers").font(.system(size: 17, weight: .heavy))
                        Spacer()
                        Text("\(pictures.count)/\(StickerStudio.maxStickers)")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.secondaryText)
                    }
                    LazyVGrid(columns: columns, spacing: 10) {
                        AddStickerTile(selection: $picking, limit: min(30, StickerStudio.maxStickers - pictures.count))
                            .disabled(isReading || isCreating)
                        ForEach(pictures) { picked in
                            pictureCell(picked)
                        }
                    }
                    Text(pictures.isEmpty
                         ? "Pick pictures for your stickers. PNGs with see-through backgrounds and GIFs work best."
                         : "Tap a sticker to make it the pack's icon. Hold it to remove it.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("New Sticker Pack")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isCreating) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { Task { await create() } }.bold().disabled(!canCreate)
                }
            }
            .overlay {
                if let progress = studio.progress {
                    ProgressCard(text: "Uploading \(progress.done) of \(progress.total)…")
                } else if isCreating {
                    ProgressCard(text: "Making your pack…")
                } else if isReading {
                    ProgressCard(text: "Reading pictures…")
                }
            }
            .animation(.snappy, value: pictures.map(\.id))
            .onChange(of: picking) { _, items in
                guard !items.isEmpty else { return }
                picking = []
                Task {
                    isReading = true
                    let read = await StickerEncoder.pictures(from: items)
                    isReading = false
                    if read.isEmpty { error = "Couldn't read those pictures." }
                    pictures += read.prefix(StickerStudio.maxStickers - pictures.count)
                    if iconId == nil { iconId = pictures.first?.id }
                }
            }
            .alert("Couldn't make the pack", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
            .interactiveDismissDisabled(isCreating || !pictures.isEmpty)
            .onAppear { nameFocused = true }
        }
        .preferredColorScheme(.dark)
    }

    private func pictureCell(_ picked: PickedSticker) -> some View {
        let isIcon = picked.id == iconId
        return Group {
            if let preview = picked.preview {
                Image(uiImage: preview).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(Theme.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fit)
        .padding(6)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            if isIcon {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(hex: "#FFD25A"), lineWidth: 2)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isIcon {
                Image(systemName: "star.circle.fill").font(.system(size: 18)).foregroundStyle(Color(hex: "#FFD25A")).padding(3)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { iconId = picked.id }
        .contextMenu {
            Button(role: .destructive) {
                pictures.removeAll { $0.id == picked.id }
                if iconId == picked.id { iconId = pictures.first?.id }
            } label: { Label("Remove", systemImage: "trash") }
        }
        .accessibilityLabel(isIcon ? "Sticker, pack icon" : "Sticker")
        .accessibilityHint("Makes it the pack's icon")
        .sensoryFeedback(.selection, trigger: isIcon)
    }

    private func create() async {
        isCreating = true
        defer { isCreating = false }
        let iconIndex = pictures.firstIndex { $0.id == iconId } ?? 0
        do {
            let made = try await studio.create(name: trimmedName, summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
                                               pictures: pictures.map(\.picture), iconIndex: iconIndex)
            dismiss()
            onCreated(made)
        } catch {
            self.error = StickerError.editing(error)
        }
    }
}
