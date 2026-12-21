import AltAminoCore
import AltAminoLive
import SwiftUI

/// Amino's voice chat buttons in the message bar. Opening a live chat already plays it (you're in
/// the audience), so the teal JOIN takes you on stage, or asks a host when the chat needs that.
/// On stage: your mic and the red hang-up, which steps you back down to listening. "•••" has the
/// rest, including Stop Listening. Going back from the chat minimizes the voice chat to the floating
/// window. People who haven't joined a public chat can listen but not speak.
struct LiveBarControls: View {
    @Environment(AminoSession.self) private var session
    @Environment(LiveCenter.self) private var live
    let room: ChatRoom

    @State private var confirmLeave = false
    @State private var showAudio = false
    @State private var showReport = false
    @State private var micDenied = false

    private var call: LiveCall? {
        guard let call = live.call, call.threadId == room.threadId, !call.isEnded else { return nil }
        return call
    }
    private var isOrganizer: Bool { room.thread?.isOrganizer(session.uid) ?? false }
    /// Getting into this chat's voice chat (not another one's).
    private var isJoiningHere: Bool { live.isJoining && (live.call == nil || live.call?.threadId == room.threadId) }

    var body: some View {
        HStack(spacing: 6) {
            more
            if let call, call.role == .speaker {
                micButton(call)
                hangUp(call)
            } else if let call, call.role == .listener {
                if call.canTakeStage { stageButton(call) }
            } else {
                // Not listening (it couldn't connect, or you stopped): JOIN gets you back in.
                joinButton
            }
        }
        .animation(.snappy, value: call?.role)
        .sheet(isPresented: $showAudio) { if let call { LiveAudioSheet(call: call) } }
        .sheet(isPresented: $showReport) {
            ReportSheet(name: room.thread?.title ?? "this chat") { reason, details in
                await room.report(reason, details: details)
            }
        }
        .alert("Microphone access is off", isPresented: $micDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow AltAmino to use the microphone in Settings to talk in voice chats.")
        }
    }

    // MARK: - •••

    private var more: some View {
        Menu {
            if let call {
                Button { Task { await live.stopListening() } } label: {
                    Label("Stop Listening", systemImage: "speaker.slash")
                }
                Button {
                    call.prefersSpeaker.toggle()
                } label: {
                    Label(call.prefersSpeaker ? "Speaker" : "Earpiece",
                          systemImage: call.prefersSpeaker ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                Button { showAudio = true } label: { Label("Audio", systemImage: "slider.horizontal.3") }
            }
            if isOrganizer, let access = room.thread?.stageAccess {
                Menu {
                    Picker("Who can speak", selection: Binding(get: { access }, set: { setAccess($0) })) {
                        Text("Anyone").tag(StageAccess.open)
                        Text("Ask a Host First").tag(StageAccess.approval)
                        Text("Invited Only").tag(StageAccess.inviteOnly)
                    }
                } label: {
                    Label("Permissions", systemImage: "lock.fill")
                }
            }
            Button { showReport = true } label: { Label("Report", systemImage: "flag.fill") }
            if let call, call.isOrganizer {
                Divider()
                Button(role: .destructive) { Task { await call.endForEveryone() } } label: {
                    Label("End for Everyone", systemImage: "xmark.circle.fill")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 38)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(room.live.kind.name.capitalized) options")
    }

    // MARK: - Buttons

    private var joinButton: some View {
        Button {
            guard let thread = room.thread else { return }
            Task { await live.enter(thread, starting: false) }
        } label: {
            HStack(spacing: 5) {
                if isJoiningHere {
                    LiveWaveBars(height: 13)
                } else {
                    Image(systemName: "phone.fill").font(.system(size: 13, weight: .bold))
                }
                Text("JOIN").font(.system(size: 14, weight: .heavy))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Color(hex: "#1FAE8C"), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(live.isJoining || room.thread == nil)
        .animation(.snappy, value: isJoiningHere)
        .accessibilityLabel("Join the \(room.live.kind.name)")
    }

    private func micButton(_ call: LiveCall) -> some View {
        Button {
            Task {
                if !call.isMicOn, await !LiveAudio.requestMicrophone() { micDenied = true; return }
                await call.setMic(!call.isMicOn)
            }
        } label: {
            Image(systemName: call.isMicOn ? "mic.fill" : "mic.slash.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(call.isMicOn ? .white : Theme.unreadRed)
                .frame(width: 38, height: 38)
                .background(.white.opacity(call.isMicOn ? 0.18 : 0.92), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(call.phase != .live && call.phase != .reconnecting)
        .sensoryFeedback(.impact(weight: .light), trigger: call.isMicOn)
        .accessibilityLabel(call.isMicOn ? "Mute your mic" : "Unmute your mic")
    }

    /// Listeners: Amino's teal JOIN goes on stage when anyone may speak; otherwise it asks a host,
    /// and tapping it again while waiting takes the request back.
    private func stageButton(_ call: LiveCall) -> some View {
        let asking = !call.canSpeakFreely
        let waiting = call.hasAskedToSpeak
        let connecting = call.phase == .connecting
        return Button {
            Task {
                if call.canSpeakFreely { await call.goOnStage() }
                else if waiting { await call.withdrawRequest() }
                else { await call.askToSpeak() }
            }
        } label: {
            HStack(spacing: 5) {
                if connecting {
                    LiveWaveBars(height: 13)
                } else {
                    Image(systemName: asking ? "hand.raised.fill" : "mic.fill").font(.system(size: 13, weight: .bold))
                }
                Text(waiting ? "ASKED" : asking ? "ASK" : "JOIN").font(.system(size: 14, weight: .heavy))
            }
            .foregroundStyle(waiting ? Color(hex: "#0E3B30") : .white)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(waiting ? Theme.accent : Color(hex: "#1FAE8C"), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(connecting)
        .accessibilityLabel(asking ? (waiting ? "Take back your request to speak" : "Ask to speak") : "Join the stage")
    }

    private func hangUp(_ call: LiveCall) -> some View {
        Button { confirmLeave = true } label: {
            Image(systemName: "phone.down.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Theme.unreadRed, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(call.screening?.isPresenting == true ? "Stop hosting" : "Leave the stage")
        .confirmationDialog(call.screening?.isPresenting == true ? "Stop hosting?" : "Leave the stage?",
                            isPresented: $confirmLeave, titleVisibility: .visible) {
            if call.screening?.isPresenting == true {
                // The screening plays from your phone: stepping down would leave it blank.
                if call.isOrganizer {
                    Button("End the Screening", role: .destructive) { Task { await call.endForEveryone() } }
                }
                Button("Leave", role: .destructive) { Task { await call.leave() } }
            } else {
                Button("Leave the Stage", role: .destructive) { Task { await call.leaveStage() } }
                if call.isOrganizer {
                    Button("End for Everyone", role: .destructive) { Task { await call.endForEveryone() } }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if call.screening?.isPresenting == true {
                Text("The video plays from your phone, so it stops for everyone when you leave.")
            }
        }
    }

    private func setAccess(_ access: StageAccess) {
        Task {
            do { try await room.setStageAccess(access) } catch { live.notice = AminoError.wrap(error).message }
        }
    }
}
