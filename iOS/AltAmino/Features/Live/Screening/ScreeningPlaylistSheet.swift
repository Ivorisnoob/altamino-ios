import AltAminoCore
import AltAminoLive
import AminoKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A screening room's playlist. The presenter adds YouTube links, videos from Photos, or videos and
/// songs from Files, taps one to play it, drags to reorder and swipes to remove. Everyone else
/// sees what's playing and what's next.
struct ScreeningPlaylistSheet: View {
    @Environment(LiveCenter.self) private var live
    @Environment(\.dismiss) private var dismiss
    let room: ChatRoom

    @State private var link = ""
    @State private var isAdding = false
    @State private var photo: PhotosPickerItem?
    @State private var importingFile = false
    @State private var pickingPhoto = false
    @State private var added = 0
    @FocusState private var linkFocused: Bool

    private var screening: ScreeningRoom? {
        guard let call = live.call, call.threadId == room.threadId, !call.isEnded else { return nil }
        return call.screening
    }
    private var isPresenter: Bool { screening?.isPresenting == true }
    private var playlist: ScreeningPlaylist { screening?.playlist ?? room.live.playlist ?? ScreeningPlaylist() }
    private var totalDuration: Double { playlist.items.reduce(0) { $0 + $1.duration } }

    var body: some View {
        NavigationStack {
            List {
                if isPresenter { addSection }
                if playlist.items.isEmpty {
                    empty.listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(Array(playlist.items.enumerated()), id: \.element.id) { index, item in
                            row(item, index: index)
                        }
                        .onMove(perform: isPresenter ? { screening?.move(from: $0, to: $1) } : nil)
                        .onDelete(perform: isPresenter ? { offsets in
                            for index in offsets { screening?.remove(playlist.items[index].id) }
                        } : nil)
                    } header: {
                        HStack {
                            Text("\(playlist.items.count) \(playlist.items.count == 1 ? "item" : "items")")
                            if totalDuration > 0 { Text("· \(ScreeningPlayerView.time(totalDuration))") }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
                if isPresenter, playlist.items.count > 1 {
                    ToolbarItem(placement: .topBarLeading) { EditButton() }
                }
            }
            .animation(.snappy, value: playlist.items.map(\.id))
            .animation(.snappy, value: playlist.currentIndex)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.success, trigger: added)
        .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .videos, preferredItemEncoding: .compatible)
        .onChange(of: photo) { _, picked in
            guard let picked else { return }
            photo = nil
            Task { await addPhoto(picked) }
        }
        .fileImporter(isPresented: $importingFile, allowedContentTypes: [.movie, .audio], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await addFiles(urls) }
        }
    }

    // MARK: - Adding

    private var addSection: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color(hex: "#FF0033"))
                TextField("Paste a YouTube link", text: $link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .focused($linkFocused)
                    .onSubmit { Task { await addLink(link) } }
                if isAdding {
                    ProgressView()
                } else if link.isEmpty {
                    PasteButton(payloadType: String.self) { strings in
                        guard let text = strings.first else { return }
                        Task { @MainActor in
                            link = text
                            await addLink(text)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                    .tint(Theme.accent)
                } else {
                    Button("Add") { Task { await addLink(link) } }
                        .fontWeight(.bold)
                        .disabled(ScreeningItem.youtubeId(in: link) == nil)
                }
            }
            HStack(spacing: 10) {
                Button { pickingPhoto = true } label: {
                    sourceTile("From Photos", symbol: "photo.on.rectangle.angled")
                }
                Button { importingFile = true } label: {
                    sourceTile("From Files", symbol: "folder.fill")
                }
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        } footer: {
            Text("Videos and songs from your phone play only while you host. YouTube videos play from AltAmino's copy.")
        }
        .disabled(isAdding)
    }

    private func sourceTile(_ title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func addLink(_ text: String) async {
        guard let screening, !isAdding, !text.isEmpty else { return }
        isAdding = true
        defer { isAdding = false }
        if await screening.addYouTube(text) {
            link = ""
            linkFocused = false
            added += 1
        }
    }

    private func addPhoto(_ item: PhotosPickerItem) async {
        guard let screening else { return }
        isAdding = true
        defer { isAdding = false }
        do {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { return }
            let date = Date.now.formatted(date: .abbreviated, time: .shortened)
            await screening.addFile(movie.url, title: "Video from \(date)")
            try? FileManager.default.removeItem(at: movie.url)
            added += 1
        } catch {
            live.notice = "Couldn't load that video."
        }
    }

    private func addFiles(_ urls: [URL]) async {
        guard let screening else { return }
        isAdding = true
        defer { isAdding = false }
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            await screening.addFile(url, title: url.deletingPathExtension().lastPathComponent)
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        added += 1
    }

    // MARK: - Rows

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "film.stack").font(.system(size: 34)).foregroundStyle(Theme.tertiaryText)
            Text(isPresenter ? "Add something to watch together." : "The playlist is empty.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    private func row(_ item: ScreeningItem, index: Int) -> some View {
        let isCurrent = index == playlist.currentIndex
        let playable = screening?.canPlay(item) ?? false
        return Button {
            guard isPresenter, !isCurrent else { return }
            Task { await screening?.play(item.id) }
        } label: {
            HStack(spacing: 12) {
                thumbnail(item, isCurrent: isCurrent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 14, weight: isCurrent ? .bold : .semibold))
                        .foregroundStyle(isCurrent ? Theme.accent : .white)
                        .lineLimit(2)
                    HStack(spacing: 4) {
                        if let author = item.author { Text(author).lineLimit(1) }
                        if item.author != nil && item.duration > 0 { Text("·") }
                        if item.duration > 0 { Text(ScreeningPlayerView.time(item.duration)).monospacedDigit() }
                        if isPresenter && !playable { Text("· On another phone") }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
                if item.isDone && !isCurrent {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.tertiaryText)
                }
            }
            .opacity(item.isDone && !isCurrent ? 0.6 : (isPresenter && !playable ? 0.45 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(isCurrent ? Theme.accent.opacity(0.1) : Theme.surface)
        .accessibilityLabel("\(item.title)\(isCurrent ? ", playing" : "")")
        .accessibilityHint(isPresenter && !isCurrent ? "Plays it" : "")
    }

    private func thumbnail(_ item: ScreeningItem, isCurrent: Bool) -> some View {
        ZStack {
            if let url = item.thumbnailURL {
                RemoteImage(url: url, maxPixel: 200)
            } else {
                LinearGradient(colors: item.isAudioOnly ? [Theme.accent, Theme.purple] : [Color(hex: "#2B3550"), Color(hex: "#40305A")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: item.isAudioOnly ? "music.note" : "film")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            if isCurrent {
                Color.black.opacity(0.45)
                if playlist.status == .playing {
                    LiveWaveBars(color: Theme.accent, height: 14, barCount: 4)
                } else if playlist.status == .loading {
                    ProgressView().tint(.white).controlSize(.small)
                } else {
                    Image(systemName: "pause.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: 72, height: 41)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// A video picked from Photos, copied somewhere we can read it.
private struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}
