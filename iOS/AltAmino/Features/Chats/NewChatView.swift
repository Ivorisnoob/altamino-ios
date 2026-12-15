import AltAminoCore
import SwiftUI

/// Start a chat with people you follow: one person makes a private chat, more make a group.
struct NewChatView: View {
    @Environment(AminoSession.self) private var session
    @Environment(ChatInbox.self) private var inbox
    @Environment(\.dismiss) private var dismiss
    let ndcId: Int
    let onCreated: (ChatThread) -> Void

    @State private var people: [UserProfile] = []
    @State private var state: LoadState = .idle
    @State private var picked: [String] = []
    @State private var title = ""
    @State private var filter = ""
    @State private var isCreating = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if picked.count > 1 {
                    Section("Group name") {
                        TextField("Name your group", text: $title)
                    }
                }
                Section {
                    ForEach(shown) { person in
                        Button { toggle(person.uid) } label: {
                            HStack(spacing: 12) {
                                Avatar(url: person.icon, size: 40)
                                NameText(user: person, font: .system(size: 16, weight: .semibold))
                                Spacer()
                                Image(systemName: picked.contains(person.uid) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(picked.contains(person.uid) ? Theme.accent : Theme.tertiaryText)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("People you follow")
                } footer: {
                    if people.isEmpty, !state.isLoading {
                        Text(state.error?.message ?? "Follow people to start chats with them.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .searchable(text: $filter, prompt: "Search")
            .overlay { if state.isLoading && people.isEmpty { ProgressView() } }
            .navigationTitle(ndcId == 0 ? "New Global Chat" : "New Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button(picked.count > 1 ? "Create" : "Chat") { Task { await create() } }
                            .bold()
                            .disabled(picked.isEmpty || (picked.count > 1 && title.trimmingCharacters(in: .whitespaces).isEmpty))
                    }
                }
            }
            .task { await load() }
            .alert("Couldn't start the chat", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
        }
        .preferredColorScheme(.dark)
    }

    private var shown: [UserProfile] {
        let text = filter.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? people : people.filter { $0.nickname.localizedCaseInsensitiveContains(text) }
    }

    private func toggle(_ uid: String) {
        if let i = picked.firstIndex(of: uid) { picked.remove(at: i) } else { picked.append(uid) }
    }

    private func load() async {
        guard let uid = session.uid, state == .idle else { return }
        state = .loading
        do {
            people = try await session.client.following(uid: uid, ndcId: ndcId)
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }

    private func create() async {
        isCreating = true
        defer { isCreating = false }
        do {
            let thread: ChatThread
            if picked.count == 1 {
                thread = try await session.client.startPrivateChat(with: picked[0], ndcId: ndcId)
            } else {
                thread = try await session.client.startGroupChat(with: picked, title: title.trimmingCharacters(in: .whitespaces), ndcId: ndcId)
            }
            Task { await inbox.list(for: ndcId).load() }
            dismiss()
            onCreated(thread)
        } catch {
            self.error = AminoError.wrap(error).message
        }
    }
}
