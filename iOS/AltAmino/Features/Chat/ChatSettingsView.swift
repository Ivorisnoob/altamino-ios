import AltAminoCore
import PhotosUI
import SwiftUI

/// The gear screen: the chat's banner, its members, Do Not Disturb, Pin and Leave.
struct ChatSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AminoSession.self) private var session
    @State var settings: ChatSettings
    @State private var confirmLeave = false
    @State private var backgroundItem: PhotosPickerItem?

    private var thread: ChatThread? { settings.thread }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                banner
                members
                VStack(spacing: 0) {
                    toggleRow("Do Not Disturb", icon: "moon.fill", tint: Color(hex: "#7B61FF"), isOn: Binding(
                        get: { settings.thread?.doNotDisturb ?? false },
                        set: { on in Task { await settings.setDoNotDisturb(on) } }))
                    Divider().overlay(.white.opacity(0.08)).padding(.leading, 56)
                    toggleRow("Pin to My Chats", icon: "pin.fill", tint: Color(hex: "#FF9F0A"), isOn: Binding(
                        get: { settings.thread?.isPinned ?? false },
                        set: { on in Task { await settings.setPinned(on) } }))
                    if settings.canEditChat {
                        Divider().overlay(.white.opacity(0.08)).padding(.leading, 56)
                        let url = thread?.background
                        let working = settings.isWorking
                        PhotosPicker(selection: $backgroundItem, matching: .images) {
                            BackgroundRowLabel(url: url, isWorking: working)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 16)


                Button { confirmLeave = true } label: {
                    ZStack {
                        Text("LEAVE CONVERSATION").font(.system(size: 15, weight: .heavy)).opacity(settings.isWorking ? 0 : 1)
                        if settings.isWorking { ProgressView().tint(.white) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color(hex: "#E94B3C"), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(.white)
                }
                .buttonStyle(PressableStyle())
                .padding(.horizontal, 16)
                .disabled(settings.isWorking)
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(Theme.background)
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .topLeading) { backButton }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { if settings.membersState == .idle { await settings.loadMembers() } }
        .onChange(of: backgroundItem) { _, item in
            guard let item else { return }
            backgroundItem = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let jpeg = await Task.detached(operation: { PhotoEncoder.jpeg(from: data, maxPixel: 1600) }).value else { return }
                await settings.setBackground(jpeg)
            }
        }
        .confirmationDialog("Leave this conversation?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) { Task { await settings.leave() } }
        } message: {
            Text(thread?.kind == .privateChat ? "It will disappear from your chats." : "You can join again later if it's public.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { settings.actionError != nil }, set: { if !$0 { settings.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(settings.actionError?.message ?? "")
        }
        .sensoryFeedback(.selection, trigger: thread?.doNotDisturb)
        .sensoryFeedback(.selection, trigger: thread?.isPinned)
    }

    private var backButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 18, weight: .bold))
                .frame(width: 38, height: 38)
                .background(.ultraThinMaterial, in: Circle())
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .padding(.leading, 12)
        .accessibilityLabel("Back")
    }

    /// The chat's picture over its background, with the title and member count.
    private var banner: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let background = thread?.background {
                    RemoteImage(url: background, maxPixel: 1000)
                } else {
                    RemoteImage(url: thread?.displayIcon(me: session.uid), maxPixel: 200)
                        .blur(radius: 30)
                        .scaleEffect(1.3)
                }
            }
            .frame(height: 260)
            .frame(maxWidth: .infinity)
            .clipped()
            .overlay(LinearGradient(colors: [.black.opacity(0.35), .clear, Theme.background], startPoint: .top, endPoint: .bottom))

            HStack(alignment: .bottom, spacing: 12) {
                RemoteImage(url: thread?.displayIcon(me: session.uid), maxPixel: 200)
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(thread?.displayTitle(me: session.uid) ?? "")
                        .font(.system(size: 22, weight: .heavy))
                        .lineLimit(2)
                    if let thread, thread.kind != .privateChat {
                        Text("\(thread.membersCount) members\(thread.isPublic ? " · Public" : "")")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                .readableOnImages()
            }
            .padding(.horizontal, 16)
        }
    }

    private var members: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Members").font(.system(size: 17, weight: .heavy))
                if settings.membersState.isLoading { ProgressView().controlSize(.small) }
                Spacer()
                NavigationLink(value: PeopleRoute(kind: .chatMembers(threadId: settings.room.threadId), uid: "", ndcId: settings.room.ndcId)) {
                    Text("See All").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(settings.members) { member in
                        NavigationLink(value: ProfileRoute(member)) {
                            VStack(spacing: 5) {
                                Avatar(url: member.icon, size: 52)
                                    .overlay(alignment: .bottomTrailing) {
                                        if member.uid == thread?.host?.uid {
                                            Image(systemName: "crown.fill")
                                                .font(.system(size: 10))
                                                .padding(3)
                                                .background(Theme.leaderTag, in: Circle())
                                                .foregroundStyle(.white)
                                        }
                                    }
                                NameText(user: member, font: .system(size: 11, weight: .semibold))
                                    .frame(maxWidth: 64)
                                if member.ndcId != 0, member.level > 0 { LevelBadge(level: member.level, size: 8) }
                            }
                            .frame(width: 64)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .frame(minHeight: 96)
        }
    }

    private func toggleRow(_ title: String, icon: String, tint: Color, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .foregroundStyle(.white)
                Text(title).font(.system(size: 16, weight: .medium))
            }
        }
        .tint(Color(hex: "#4CAF93"))
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

private struct BackgroundRowLabel: View {
    let url: URL?
    let isWorking: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.fill")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(Color(hex: "#34C759"), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .foregroundStyle(.white)
            Text("Change Background").font(.system(size: 16, weight: .medium))
            Spacer()
            if isWorking {
                ProgressView()
            } else {
                RemoteImage(url: url, maxPixel: 120)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.tertiaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

}
