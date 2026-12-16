import AltAminoCore
import PhotosUI
import SwiftUI

/// Change your avatar, nickname and bio.
struct EditProfileView: View {
    @Environment(\.dismiss) private var dismiss
    let model: ProfileModel

    @State private var nickname = ""
    @State private var bio = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var newAvatar: UIImage?
    @State private var newAvatarJPEG: Data?
    @State private var isSaving = false
    @State private var bioPreview = false
    @State private var restoredBio = false
    @State private var confirmClose = false

    private var draftKey: String { Drafts.bio(ndcId: model.ndcId) }
    private var bioChanged: Bool { bio != (model.profile?.bio ?? "") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    let icon = model.profile?.icon
                    let picked = newAvatar
                    HStack {
                        Spacer()
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            AvatarPickerLabel(icon: icon, picked: picked)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Nickname") {
                    TextField("Nickname", text: $nickname)
                        .textInputAutocapitalization(.never)
                }
                Section {
                    if bioPreview {
                        RichContent(raw: bio.isEmpty ? " " : bio, media: model.profile?.media ?? [], size: 15)
                            .padding(.vertical, 4)
                    } else {
                        AltMarkEditor(text: $bio, placeholder: "Tell people about yourself", font: .systemFont(ofSize: 16), minHeight: 120)
                            .padding(.vertical, 4)
                    }
                } header: {
                    HStack {
                        Text("Bio")
                        Spacer()
                        Button(bioPreview ? "Edit" : "Preview") {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            withAnimation(.snappy) { bioPreview.toggle() }
                        }
                            .font(.system(size: 13, weight: .semibold))
                            .textCase(nil)
                    }
                } footer: {
                    if restoredBio {
                        HStack {
                            Text("Your unsaved bio was restored.")
                            Button("Use Saved Bio") {
                                Drafts.delete(draftKey)
                                bio = model.profile?.bio ?? ""
                                restoredBio = false
                            }
                            .font(.footnote.weight(.semibold))
                        }
                    }
                }
                if model.ndcId != 0 {
                    Section {
                    } footer: {
                        Text("This changes your profile in this community only.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if bioChanged { confirmClose = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") {
                            isSaving = true
                            Task {
                                let ok = await model.saveEdits(nickname: nickname.trimmingCharacters(in: .whitespaces),
                                                               bio: bio, avatarJPEG: newAvatarJPEG)
                                isSaving = false
                                if ok { Drafts.delete(draftKey); dismiss() }
                            }
                        }
                        .bold()
                        .disabled(nickname.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .onAppear {
                nickname = model.profile?.nickname ?? ""
                bio = model.profile?.bio ?? ""
                if let draft = Drafts.load(draftKey), draft.text != bio {
                    bio = draft.text
                    restoredBio = true
                }
            }
            // Unsaved bio edits survive closing the app.
            .task(id: bio) {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                if bioChanged { Drafts.save(Draft(text: bio), key: draftKey) } else { Drafts.delete(draftKey) }
            }
            .confirmationDialog("Keep your bio changes?", isPresented: $confirmClose, titleVisibility: .visible) {
                Button("Keep as Draft") { Drafts.save(Draft(text: bio), key: draftKey); dismiss() }
                Button("Discard Changes", role: .destructive) { Drafts.delete(draftKey); dismiss() }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                    let jpeg = await Task.detached { PhotoEncoder.jpeg(from: data, maxPixel: 1024) }.value
                    newAvatarJPEG = jpeg
                    newAvatar = jpeg.flatMap(UIImage.init(data:))
                }
            }
            .alert("Couldn't save", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(model.actionError?.message ?? "") }
        }
        .preferredColorScheme(.dark)
    }
}

private struct AvatarPickerLabel: View {
    let icon: URL?
    let picked: UIImage?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let picked {
                    Image(uiImage: picked).resizable().scaledToFill()
                } else {
                    RemoteImage(url: icon, maxPixel: 300)
                }
            }
            .frame(width: 96, height: 96)
            .clipShape(Circle())
            Image(systemName: "camera.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 30, height: 30)
                .background(Theme.accent, in: Circle())
                .overlay(Circle().strokeBorder(Theme.background, lineWidth: 2))
        }
    }

}
