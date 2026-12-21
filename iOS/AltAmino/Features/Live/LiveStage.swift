import AltAminoCore
import AltAminoLive
import SwiftUI

/// Amino's green "GO LIVE ▶" under the chat title, hanging over the messages. Shown to
/// organizers while nothing is live; joining a running voice chat is in the message bar.
struct GoLivePill: View {
    @Environment(AminoSession.self) private var session
    @Environment(LiveCenter.self) private var live
    let room: ChatRoom
    let thread: ChatThread?
    @State private var choosing = false

    var body: some View {
        Group {
            if let thread, thread.isMember, thread.isOrganizer(session.uid), !room.live.isLive, !live.isIn(threadId: room.threadId) {
                Button { choosing = true } label: {
                    HStack(spacing: 6) {
                        Text("GO LIVE").font(.system(size: 14, weight: .heavy))
                        if live.isJoining {
                            LiveWaveBars(height: 11, barCount: 3)
                        } else {
                            Image(systemName: "play.fill").font(.system(size: 10, weight: .black))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Color(hex: "#1E8A6C"), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(hex: "#7BE8C8").opacity(0.8), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                }
                .buttonStyle(PressableStyle())
                .disabled(live.isJoining)
                .padding(.leading, 14)
                .padding(.top, 6)
                .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
                .accessibilityLabel("Go live")
            }
        }
        .animation(.snappy, value: room.live.isLive)
        .confirmationDialog("Go Live", isPresented: $choosing, titleVisibility: .visible) {
            Button("Start a Voice Chat") { start(.voice) }
            Button("Start a Screening Room") { start(.screening) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Voice chats are for talking. In a screening room you play videos and music for everyone to watch together.")
        }
    }

    private func start(_ kind: LiveKind) {
        guard let thread = room.thread ?? thread else { return }
        Task { await live.enter(thread, starting: true, kind: kind) }
    }
}

/// Amino's live stage over the top of the chat while a voice chat runs (joined or not): the host
/// on the left with everyone else in a strip beside them, and six seats for the other speakers.
struct LiveStageView: View {
    @Environment(AminoSession.self) private var session
    @Environment(LiveCenter.self) private var live
    let room: ChatRoom
    let thread: ChatThread?
    var showsSeats = true
    /// Opens someone's card (the chat shows it over everything).
    var onPerson: (LiveMember) -> Void = { _ in }

    @State private var showRequests = false
    @State private var showInvite = false
    @State private var showEveryone = false

    static let seatCount = 6
    static let seatSize: CGFloat = 60
    /// A seat and the name under it.
    static let seatHeight: CGFloat = 86

    private var call: LiveCall? {
        guard let call = live.call, call.threadId == room.threadId, !call.isEnded else { return nil }
        return call
    }
    private var status: LiveBoard.Status { room.live }
    /// The chat's host when they're on stage, else whoever is first (the one who started it).
    private var host: LiveMember? {
        status.speakers.first { $0.uid == (room.thread ?? thread)?.host?.uid } ?? status.speakers.first
    }
    private var seated: [LiveMember] { status.speakers.filter { $0.uid != host?.uid } }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                hostSeat
                strip
            }
            if showsSeats {
                seats.transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .animation(.snappy, value: status.members.map(\.uid))
        .sheet(isPresented: $showRequests) {
            if let call { LiveRequestsSheet(call: call) }
        }
        .sheet(isPresented: $showInvite) {
            LiveInviteSheet(room: room)
        }
        .sheet(isPresented: $showEveryone) {
            LiveListenersSheet(room: room) { member in
                showEveryone = false
                onPerson(member)
            }
        }
    }

    @ViewBuilder private var hostSeat: some View {
        if let host {
            Button { onPerson(host) } label: {
                LiveSeat(member: host, call: call, size: 56, label: .host)
            }
            .buttonStyle(.plain)
        } else {
            Color.clear.frame(width: 56, height: 56)
        }
    }

    /// The count, then everyone but the host: speakers, a divider, listeners. Then invite.
    private var strip: some View {
        HStack(spacing: 8) {
            Button { showEveryone = true } label: {
                VStack(spacing: 2) {
                    Image(systemName: "headphones")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.accent)
                    Text("\(status.members.count)")
                        .font(.system(size: 16, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                .frame(width: 28, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(status.members.count) in the voice chat")
            .accessibilityHint("Shows everyone")

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(seated) { member in stripAvatar(member) }
                    if !seated.isEmpty && !status.listeners.isEmpty {
                        Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 24)
                    }
                    ForEach(status.listeners) { member in stripAvatar(member) }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)

            if let call, call.isOrganizer, !call.speakRequests.isEmpty {
                Button { showRequests = true } label: {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Theme.accent.opacity(0.35), in: Circle())
                        .overlay(alignment: .topTrailing) {
                            Text("\(call.speakRequests.count)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(Theme.unreadRed, in: Capsule())
                                .offset(x: 4, y: -4)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(call.speakRequests.count) asking to speak")
            }

            if (room.thread ?? thread)?.isMember == true {
                inviteButton
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 52)
        .background(.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var inviteButton: some View {
            Button { showInvite = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Invite people to the voice chat")
    }

    private func stripAvatar(_ member: LiveMember) -> some View {
        Button { onPerson(member) } label: {
            LiveSeat(member: member, call: call, size: 34, label: .none)
        }
        .buttonStyle(.plain)
    }

    /// Two rows of three; empty seats are faint silhouettes you can tap to take.
    private var seats: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 3)
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(0..<Self.seatCount, id: \.self) { index in
                if index < seated.count {
                    let member = seated[index]
                    Button { onPerson(member) } label: {
                        LiveSeat(member: member, call: call, size: Self.seatSize, label: .name)
                    }
                    .buttonStyle(.plain)
                    .frame(height: Self.seatHeight, alignment: .top)
                } else {
                    Button { takeSeat() } label: {
                        // The same circle a seated person's avatar fills, so the grid lines up.
                        Circle()
                            .fill(.white.opacity(0.08))
                            .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1))
                            .overlay {
                                Image(systemName: "person.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(.white.opacity(0.28))
                            }
                            .frame(width: Self.seatSize, height: Self.seatSize)
                            .frame(maxWidth: .infinity, maxHeight: Self.seatHeight, alignment: .top)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Empty seat")
                    .accessibilityHint(call?.role == .speaker ? "" : "Joins the stage")
                }
            }
        }
    }

    /// An empty seat: listeners step up (or ask); people not in it yet join, on stage if the chat
    /// lets them. Only members can take a seat; anyone else is told to join the chat first.
    private func takeSeat() {
        guard let thread = room.thread ?? thread else { return }
        guard thread.isMember else {
            live.notice = "Join the chat to take a seat."
            return
        }
        if let call {
            guard call.role == .listener else { return }
            Task { await call.goOnStage() }
        } else {
            Task { await live.enter(thread, starting: false) }
        }
    }
}

/// One person in the live stage: avatar with a ring while they talk, a red mic over it while
/// they're muted, and their name or Amino's "Host" tag. Talking and mute states are only known
/// once you've joined (they come from the audio).
struct LiveSeat: View {
    enum Label { case none, name, host }

    @Environment(AminoSession.self) private var session
    let member: LiveMember
    let call: LiveCall?
    var size: CGFloat
    var label: Label

    var body: some View {
        let isMe = member.uid == session.uid
        let level = CGFloat(call?.levels[member.uid] ?? 0)
        let talking = level > 0.02
        let muted = call.map { member.role == .speaker && !$0.openMics.contains(member.uid) } ?? false
        let mutedForMe = call?.isMutedForMe(member.uid) ?? false
        VStack(spacing: 5) {
            Avatar(user: member.profile, size: size)
                .overlay {
                    Circle()
                        .strokeBorder(Theme.accent, lineWidth: talking ? max(2, size / 22) : 0)
                        .scaleEffect(1.06 + min(level, 1) * 0.12)
                        .animation(.easeOut(duration: 0.15), value: level)
                }
                .overlay {
                    if (muted || mutedForMe) && size > 40 {
                        Circle().fill(.black.opacity(0.35))
                        Image(systemName: mutedForMe ? "speaker.slash.fill" : "mic.slash.fill")
                            .font(.system(size: size * 0.32, weight: .bold))
                            .foregroundStyle(mutedForMe ? .orange : Theme.unreadRed)
                    }
                }
                .overlay(alignment: .bottom) {
                    if label == .host {
                        Text("Host")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color(hex: "#3A3A3E").opacity(0.92), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .offset(y: 7)
                    }
                }
            if label == .name {
                Group {
                    if isMe {
                        Text("Me").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    } else {
                        NameText(user: member.profile, font: .system(size: 14, weight: .semibold))
                    }
                }
                .frame(maxWidth: size + 40)
                .readableOnImages()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(isMe ? "You" : member.profile.nickname)\(label == .host ? ", host" : "")\(talking ? ", talking" : "")\(muted ? ", muted" : "")")
    }
}

/// The pulsing red "live" dot.
struct LiveDot: View {
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(Theme.unreadRed)
            .frame(width: 8, height: 8)
            .background(Circle().fill(Theme.unreadRed.opacity(0.4)).scaleEffect(pulse ? 2.2 : 1).opacity(pulse ? 0 : 1))
            .onAppear {
                withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulse = true }
            }
            .accessibilityHidden(true)
    }
}

