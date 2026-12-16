import AltAminoCore
import AltAminoLive
import SwiftUI

/// Amino's green "GO LIVE ▶" (or "JOIN LIVE") under the chat title, hanging over the messages.
/// Organizers start a voice chat with it; anyone in the chat joins a running one.
struct LiveEntryPill: View {
    @Environment(AminoSession.self) private var session
    @Environment(LiveCenter.self) private var live
    let room: ChatRoom
    let thread: ChatThread?

    @State private var choosing = false
    @State private var confirmSwitch = false
    @State private var isBusy = false
    @State private var error: String?

    var body: some View {
        Group {
            if let thread, thread.isMember, !live.isIn(threadId: room.threadId) {
                if room.live.isLive {
                    pill(joinLabel(room.live), live: true) { join(thread) }
                } else if thread.isOrganizer(session.uid) {
                    pill(Text("GO LIVE"), live: false) { choosing = true }
                }
            }
        }
        .animation(.snappy, value: room.live.isLive)
        .confirmationDialog("Go Live", isPresented: $choosing, titleVisibility: .visible) {
            Button("Start a Voice Chat") { if let thread { start(thread) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everyone in this chat can join and listen.")
        }
        .confirmationDialog("Leave your other voice chat?", isPresented: $confirmSwitch, titleVisibility: .visible) {
            Button("Leave and Join") { if let thread { join(thread, confirmed: true) } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Voice chat", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private func joinLabel(_ status: LiveBoard.Status) -> Text {
        let count = status.members.count
        return Text("JOIN LIVE") + Text(count > 0 ? "  \(count)" : "").foregroundColor(.white.opacity(0.75))
    }

    private func pill(_ label: Text, live isLive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isLive { LiveDot() }
                label.font(.system(size: 14, weight: .heavy))
                if isBusy {
                    ProgressView().controlSize(.mini).tint(.white)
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
        .disabled(isBusy)
        .padding(.leading, 14)
        .padding(.top, 6)
        .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
        .accessibilityLabel(isLive ? "Join the voice chat" : "Start a voice chat")
    }

    private func start(_ thread: ChatThread) {
        run { try await live.start(.voice, in: room.thread ?? thread) }
    }

    private func join(_ thread: ChatThread, confirmed: Bool = false) {
        if !confirmed, live.call != nil {
            confirmSwitch = true
            return
        }
        run { try await live.join(room.thread ?? thread) }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isBusy = true
        Task {
            do { try await work() } catch { self.error = AminoError.wrap(error).message }
            isBusy = false
        }
    }
}

/// The live session docked under the chat header while you're in it: who's on stage (with a ring
/// that grows as they talk), how many listen, and your controls.
struct LiveStage: View {
    let call: LiveCall
    @State private var collapsed = false
    @State private var person: LiveMember?
    @State private var showListeners = false
    @State private var showAudio = false
    @State private var showRequests = false
    @State private var confirmLeave = false

    var body: some View {
        VStack(spacing: 10) {
            header
            if !collapsed {
                speakers
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            controls
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial.opacity(0.92))
        .background(Color.black.opacity(0.25))
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 18, bottomTrailingRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
        .animation(.snappy, value: collapsed)
        .animation(.snappy, value: call.speakers.map(\.uid))
        .sheet(item: $person) { member in
            LiveMemberSheet(call: call, member: member)
        }
        .sheet(isPresented: $showListeners) { LiveListenersSheet(call: call) }
        .sheet(isPresented: $showAudio) { LiveAudioSheet(call: call) }
        .sheet(isPresented: $showRequests) { LiveRequestsSheet(call: call) }
        .confirmationDialog("Leave the voice chat?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave") { Task { await call.leave() } }
            if call.isOrganizer {
                Button("End for Everyone", role: .destructive) { Task { await call.endForEveryone() } }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Voice chat", isPresented: Binding(get: { call.notice != nil }, set: { if !$0 { call.notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(call.notice ?? "") }
        .sensoryFeedback(.impact(weight: .light), trigger: call.isMicOn)
    }

    private var header: some View {
        HStack(spacing: 8) {
            LiveDot()
            Text("Voice Chat").font(.system(size: 14, weight: .heavy))
            switch call.phase {
            case .connecting:
                Text("Connecting…").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
            case .reconnecting:
                Text("Reconnecting…").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
            default:
                if let started = call.startedAt {
                    Text(started, style: .timer).font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.secondaryText)
                }
            }
            Spacer(minLength: 4)
            Button { showListeners = true } label: {
                Label("\(call.listeners.count)", systemImage: "headphones")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(call.listeners.count) listening")
            Button { collapsed.toggle() } label: {
                Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(collapsed ? "Show speakers" : "Hide speakers")
        }
        .foregroundStyle(.white)
    }

    private var speakers: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(call.speakers) { member in
                    Button { person = member } label: {
                        LiveSeat(call: call, member: member, size: 52)
                    }
                    .buttonStyle(.plain)
                }
                if call.speakers.isEmpty {
                    Text("No one is on stage")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(height: 70)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if call.role == .speaker {
                RoundControl(symbol: call.isMicOn ? "mic.fill" : "mic.slash.fill",
                             tint: call.isMicOn ? .white : Theme.unreadRed,
                             fill: call.isMicOn ? .white.opacity(0.16) : .white,
                             label: call.isMicOn ? "Mute" : "Unmute") {
                    Task { await call.setMic(!call.isMicOn) }
                }
            } else if call.role == .listener {
                if call.hasAskedToSpeak {
                    CapsuleControl(title: "Waiting…", symbol: "hand.raised.fill", tint: Theme.accent) {
                        Task { await call.withdrawRequest() }
                    }
                    .accessibilityLabel("Waiting for a host. Tap to cancel your request.")
                } else {
                    CapsuleControl(title: call.canSpeakFreely ? "Speak" : "Ask to Speak",
                                   symbol: call.canSpeakFreely ? "mic.fill" : "hand.raised.fill", tint: .white) {
                        Task { await call.goOnStage() }
                    }
                }
            }
            RoundControl(symbol: "slider.horizontal.3", tint: .white, fill: .white.opacity(0.16), label: "Audio") {
                showAudio = true
            }
            if call.isOrganizer && !call.speakRequests.isEmpty {
                Button { showRequests = true } label: {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(.white.opacity(0.16), in: Circle())
                        .overlay(alignment: .topTrailing) {
                            Text("\(call.speakRequests.count)")
                                .font(.system(size: 11, weight: .bold))
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Theme.unreadRed, in: Capsule())
                                .offset(x: 4, y: -4)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(call.speakRequests.count) waiting to speak")
            }
            if collapsed {
                HStack(spacing: -8) {
                    ForEach(call.speakers.prefix(5)) { member in
                        LiveSeat(call: call, member: member, size: 26, showsName: false)
                    }
                }
                .padding(.leading, 4)
            }
            Spacer(minLength: 0)
            Button {
                if call.isOrganizer { confirmLeave = true } else { Task { await call.leave() } }
            } label: {
                Text("Leave")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Color(hex: "#E94B3C"), in: Capsule())
            }
            .buttonStyle(PressableStyle())
        }
        .foregroundStyle(.white)
    }
}

/// One person on stage: their avatar with a talking ring and a muted badge, and their name.
struct LiveSeat: View {
    let call: LiveCall
    let member: LiveMember
    var size: CGFloat
    var showsName = true

    var body: some View {
        let level = CGFloat(call.levels[member.uid] ?? 0)
        let talking = level > 0.02
        let micOn = call.openMics.contains(member.uid)
        let mutedForMe = call.isMutedForMe(member.uid)
        VStack(spacing: 4) {
            Avatar(user: member.profile, size: size)
                .background {
                    Circle()
                        .fill(Theme.accent.opacity(talking ? 0.35 : 0))
                        .scaleEffect(1.08 + min(level, 1) * 0.3)
                }
                .overlay {
                    Circle()
                        .strokeBorder(Theme.accent, lineWidth: talking ? max(2, size / 22) : 0)
                        .scaleEffect(1.08)
                }
                .overlay(alignment: .bottomTrailing) {
                    if size > 30 && (!micOn || mutedForMe) {
                        Image(systemName: mutedForMe ? "speaker.slash.fill" : "mic.slash.fill")
                            .font(.system(size: size * 0.2, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: size * 0.38, height: size * 0.38)
                            .background(mutedForMe ? Color.orange : Theme.unreadRed, in: Circle())
                            .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 1))
                    }
                }
                .animation(.easeOut(duration: 0.15), value: level)
            if showsName {
                NameText(user: member.profile, font: .system(size: 11, weight: .semibold))
                    .frame(maxWidth: size + 14)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(member.profile.nickname)\(talking ? ", talking" : "")\(micOn ? "" : ", muted")")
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

struct RoundControl: View {
    let symbol: String
    let tint: Color
    let fill: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(fill, in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }
}

struct CapsuleControl: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(tint)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(.white.opacity(0.16), in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}
