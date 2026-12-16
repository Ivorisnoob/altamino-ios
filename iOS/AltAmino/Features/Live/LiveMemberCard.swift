import AltAminoCore
import AltAminoLive
import SwiftUI

/// Amino's card for someone in a voice chat: their avatar over the top edge, name, level, titles
/// and bio, then Start Chat and Profile. Below that, what you can do with them in the voice chat:
/// hosts invite listeners to speak, move speakers off stage and remove people from the chat; you
/// can quit the stage or leave. Your own volume for them sits in the middle (an AltAmino extra).
struct LiveMemberCard: View {
    @Environment(AminoSession.self) private var session
    @Environment(LiveCenter.self) private var live
    @Environment(\.dismiss) private var dismiss
    @Environment(\.navigator) private var navigator

    let room: ChatRoom
    let member: LiveMember

    @State private var model: ProfileModel?
    @State private var reporting = false
    @State private var confirmRemove = false
    @State private var confirmLeaveChat = false
    @State private var isStartingChat = false

    private var call: LiveCall? {
        guard let call = live.call, call.threadId == room.threadId, !call.isEnded else { return nil }
        return call
    }
    private var isMe: Bool { member.uid == session.uid }
    /// The member as the session knows them now (their role can change while this is open).
    private var current: LiveMember { room.live.members.first { $0.uid == member.uid } ?? member }
    private var profile: UserProfile { model?.profile ?? member.profile }
    private var isOrganizer: Bool { (room.thread)?.isOrganizer(session.uid) ?? false }
    private var canRemove: Bool {
        guard let thread = room.thread, let me = session.uid, !isMe, member.uid != thread.host?.uid, thread.kind != .privateChat else { return false }
        return thread.host?.uid == me || thread.coHostIds.contains(me)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                    .padding(.top, 52)
                    .padding(.horizontal, 20)
                if isMe {
                    myActions
                } else {
                    theirActions
                }
            }
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                Color(.systemBackground)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous))
                    .padding(.top, 44)
                    .ignoresSafeArea(edges: .bottom)
            }
            .overlay(alignment: .top) { avatar }
            .overlay(alignment: .topLeading) {
                if !isMe {
                    Button { reporting = true } label: {
                        Image(systemName: "flag.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 48)
                    .padding(.leading, 8)
                    .accessibilityLabel("Report \(profile.nickname)")
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .environment(\.colorScheme, .light)
        .presentationDetents([.medium, .large])
        .presentationBackground(.clear)
        .presentationDragIndicator(.hidden)
        .task {
            if model == nil {
                let fresh = ProfileModel(session: session, uid: member.uid, ndcId: room.ndcId, preview: member.profile)
                model = fresh
                await fresh.loadProfile()
            }
        }
        .sheet(isPresented: $reporting) {
            ReportSheet(name: profile.nickname) { reason, details in
                await model?.report(reason, details: details) ?? false
            }
        }
        .confirmationDialog("Remove \(profile.nickname) from the chat?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { remove(allowRejoin: true) }
            Button("Remove and Don't Let Back In", role: .destructive) { remove(allowRejoin: false) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Leave this chat?", isPresented: $confirmLeaveChat, titleVisibility: .visible) {
            Button("Leave Chatroom", role: .destructive) { leaveChat() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll leave the voice chat too.")
        }
    }

    // MARK: - Top

    private var avatar: some View {
        Avatar(user: profile, size: 88)
            .overlay(Circle().strokeBorder(.white, lineWidth: 3).padding(-2))
            .overlay(alignment: .bottomTrailing) {
                if profile.isOnline {
                    Circle()
                        .fill(Color(hex: "#3BD16F"))
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                        .offset(x: -4, y: -4)
                }
            }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                NameText(user: profile, font: .system(size: 20, weight: .heavy), defaultColor: Color(hex: "#1C1C1E"))
                LevelBadge(level: profile.level, size: 10)
            }
            if !profile.titles.isEmpty {
                HStack(spacing: 5) {
                    ForEach(Array(profile.titles.prefix(3).enumerated()), id: \.offset) { _, title in
                        Text(title.title)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(title.color.map { Color(hex: $0) } ?? Theme.accent, in: Capsule())
                    }
                }
            }
            if isMe {
                Text(profile.isOnline ? "Currently Online" : "Online")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: "#3BD16F"))
            } else if !profile.bio.isEmpty {
                Text(profile.bio)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                if !isMe {
                    Button(action: startChat) {
                        ZStack {
                            Text("START CHAT").opacity(isStartingChat ? 0 : 1)
                            if isStartingChat { ProgressView().tint(.white) }
                        }
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Color(hex: "#3BBF6A"), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(isStartingChat)
                }
                Button(action: openProfile) {
                    Text("PROFILE")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(Color(hex: "#2C3E66"))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(hex: "#2C3E66"), lineWidth: 1.5))
                }
                .buttonStyle(PressableStyle())
            }
            .padding(.top, 8)
        }
        .padding(.bottom, 16)
    }

    // MARK: - Actions

    @ViewBuilder private var theirActions: some View {
        if let call {
            if current.role == .speaker || current.role == .listener {
                volumeControl(call)
            }
            if isOrganizer && current.role == .listener {
                row("Invite to Speak", symbol: "mic.fill", style: .green) {
                    Task { await call.approve(member.uid) }
                    dismiss()
                }
            }
            if isOrganizer && current.role == .speaker {
                row("Move to Listeners", symbol: "arrow.down.circle.fill", style: .plain) {
                    Task { await call.moveToListeners(member.uid) }
                    dismiss()
                }
            }
        }
        if canRemove {
            row("Remove from chat", symbol: nil, style: .red) { confirmRemove = true }
        }
        Spacer(minLength: 20)
    }

    @ViewBuilder private var myActions: some View {
        if let call {
            if call.role == .speaker {
                row("Quit as Voice Participant", symbol: nil, style: .plain) {
                    Task { await call.leaveStage() }
                    dismiss()
                }
            }
            row("Leave Voice Chat", symbol: nil, style: .plain) {
                Task { await live.leave() }
                dismiss()
            }
        }
        if room.thread?.isMember == true {
            row("Leave Chatroom", symbol: nil, style: .red) { confirmLeaveChat = true }
        }
        Spacer(minLength: 20)
    }

    private enum RowStyle { case plain, green, red }

    private func row(_ title: String, symbol: String?, style: RowStyle, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 16, weight: style == .green ? .heavy : .semibold))
            .foregroundStyle(style == .green ? .white : style == .red ? Color(hex: "#E5484D") : Color(hex: "#1C1C1E"))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(style == .green ? Color(hex: "#3BBF6A") : .clear)
            .overlay(alignment: .top) { Divider() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func volumeControl(_ call: LiveCall) -> some View {
        let muted = call.isMutedForMe(member.uid)
        let volume = call.volume(for: member.uid)
        return HStack(spacing: 10) {
            Button { call.setMutedForMe(!muted, uid: member.uid) } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(muted ? .orange : .secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(muted ? "Unmute for me" : "Mute for me")
            Slider(value: Binding(get: { volume }, set: { call.setVolume($0, for: member.uid) }), in: 0...2, step: 0.05)
                .tint(Color(hex: "#3BBF6A"))
                .disabled(muted)
                .accessibilityLabel("Volume for you")
            Text(muted ? "Off" : "\(Int((volume * 100).rounded()))%")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: - Doing things

    private func openProfile() {
        dismiss()
        navigator.push(ProfileRoute(uid: member.uid, ndcId: room.ndcId, preview: profile))
    }

    private func startChat() {
        guard let model else { return }
        isStartingChat = true
        Task {
            let thread = await model.privateChat()
            isStartingChat = false
            guard let thread else { return }
            dismiss()
            navigator.push(ChatRoute(thread))
        }
    }

    private func remove(allowRejoin: Bool) {
        Task {
            do {
                try await room.remove(member.uid, allowRejoin: allowRejoin)
                dismiss()
            } catch {
                live.notice = AminoError.wrap(error).message
            }
        }
    }

    private func leaveChat() {
        Task {
            if live.isIn(threadId: room.threadId) { await live.leave() }
            let left = await ChatSettings(session: session, room: room).leave()
            dismiss()
            if left { navigator.pop() }
        }
    }
}
