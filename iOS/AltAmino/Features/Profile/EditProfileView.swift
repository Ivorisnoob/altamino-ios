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
                Section("Bio") {
                    TextField("Tell people about yourself", text: $bio, axis: .vertical)
                        .lineLimit(4...12)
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
                    Button("Cancel") { dismiss() }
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
                                if ok { dismiss() }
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
